// Capturas de las pantallas con datos de ejemplo y fuentes reales.
// No forma parte de la batería normal de tests. Para regenerarlas:
//   flutter test tool/screenshots --update-goldens
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:centinela/app/home_page.dart';
import 'package:centinela/app/keys/user_keys.dart';
import 'package:centinela/app/library/library.dart';
import 'package:centinela/app/library/plant_photos.dart';
import 'package:centinela/app/map/map_view.dart';
import 'package:centinela/app/map/offline_areas.dart';
import 'package:centinela/app/map/relief.dart';
import 'package:centinela/app/map/packs.dart';
import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/app/map/tile_map.dart';
import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/app/sat/sat_service.dart';
import 'package:centinela/app/screens/ask_screen.dart';
import 'package:centinela/app/screens/imint_reports.dart';
import 'package:centinela/app/screens/imint_zones.dart';
import 'package:centinela/app/screens/intel_hub.dart';
import 'package:centinela/app/screens/map_layers.dart';
import 'package:centinela/app/screens/plant_screen.dart';
import 'package:centinela/app/screens/saber_screen.dart';
import 'package:centinela/app/screens/satellite_sheet.dart';
import 'package:centinela/app/screens/situation_screen.dart';
import 'package:centinela/app/screens/vhr_image.dart';
import 'package:centinela/app/screens/watch_imint.dart';
import 'package:centinela/app/screens/world_map_screen.dart';
import 'package:centinela/app/ui/appearance.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/plants.dart';
import 'package:centinela/core/remedies.dart';
import 'package:centinela/core/safety.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/vhr.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_voices.dart';
import 'package:centinela/modules/osint/engine/casebook.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/foresight.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'intel_fixture.dart';
import '../../test/support/fake_tiles.dart';
import '../../test/support/imint_demo.dart';
import '../../test/support/situation_demo.dart';
import '../../test/support/vhr_demo.dart';

class _Demo implements SurvivalModule {
  _Demo(this.id, this.name, this.description, [this.unavailable]);
  @override
  final String id;
  @override
  final String name;
  @override
  final String description;
  final String? unavailable;
  @override
  EnergyCost get energyCost => EnergyCost.low;
  @override
  Future<Availability> checkAvailability() async =>
      unavailable == null ? const Availability.ok() : Availability.unavailable(unavailable!);
  @override
  Future<void> start(ModuleContext ctx) async {}
  @override
  Future<void> stop() async {}
}

Future<void> _loadFonts() async {
  Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(file('assets/fonts/Inter-$w.ttf'));
  }
  await inter.load();
  await (FontLoader('IBMPlexMono')..addFont(file('assets/fonts/IBMPlexMono-Regular.ttf'))).load();
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '/opt/sdk/flutter';
  await (FontLoader(
    'MaterialIcons',
  )..addFont(file('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'))).load();
}

ModuleHost _host() => ModuleHost(
  modules: [
    _Demo('intel', 'Inteligencia', 'Cruza las señales de todos los módulos y genera alertas.'),
    _Demo('energy', 'Energía', 'Mide el consumo y predice cuánto dura la batería.'),
    _Demo('environment', 'Entorno', 'Barómetro: detecta caídas de presión antes de una tormenta.'),
    _Demo('radar_ble', 'Radar Bluetooth', 'Detecta dispositivos cercanos y si se acercan.'),
    _Demo('mesh', 'Grupo (malla)', 'Mensajes entre móviles sin cobertura, por Bluetooth y LoRa.'),
    _Demo('navigation', 'Navegación', 'GPS sin cobertura: puntos marcados y camino de vuelta.'),
    _Demo('emergency', 'Emergencias', 'Número de emergencia del país donde estás, también sin cobertura.'),
    _Demo('compass', 'Brújula', 'Norte real con el magnetómetro. Solo se enciende con el mapa abierto.'),
    _Demo('osint', 'Vigía mundial', 'Lo que pasa en el mundo y lo que te afecta a ti: avisos oficiales de tu zona.'),
    _Demo('background', 'Segundo plano', 'Mantiene la vigilancia con la pantalla apagada.', 'Solo en Android'),
  ],
);

/// Hora fija de las capturas: salen iguales cada vez. A esta hora de la
/// tarde, el Panel ya avisa de a qué hora salir para volver con luz.
final _now = DateTime.utc(2026, 12, 17, 16, 5);

void _feed(ModuleHost host, {bool messages = true}) {
  final now = _now;
  final bus = host.bus;
  for (var m = 175; m >= 0; m -= 5) {
    final hPa = 1016.2 - (175 - m) * 0.019 + (m % 20 == 0 ? 0.15 : 0);
    bus.publish(
      PressureTrend(
        source: 'environment',
        at: now.subtract(Duration(minutes: m)),
        currentHPa: hPa,
        changePer3h: -3.4,
        windowMinutes: 180,
      ),
    );
  }
  bus
    ..publish(
      EmergencyInfo(
        source: 'emergency',
        at: now,
        contact: const EmergencyContact(
          countryCode: 'es',
          country: 'España',
          number: '112',
          reaches: 'todo',
          police: '112',
          ambulance: '112',
          fire: '112',
        ),
      ),
    )
    ..publish(PressureSample(source: 'environment', at: now, hPa: 1012.9))
    ..publish(BatteryStatus(source: 'energy', at: now, level: 73, charging: false))
    ..publish(BatteryForecast(source: 'energy', at: now, level: 73, percentPerHour: 7.3, minutesToEmpty: 560));
  for (final (k, d, a) in [
    ('3fa21c09', 4.0, true),
    ('91bc7e12', 11.0, false),
    ('c04d5a33', 26.0, false),
    ('6e1f0b44', 48.0, false),
    ('ab77e955', 82.0, false),
  ]) {
    bus.publish(
      ProximityDetected(
        source: 'radar_ble',
        at: now,
        key: k,
        rssi: -59 - (d * 0.6).round(),
        distanceM: d,
        approaching: a,
      ),
    );
  }
  bus
    ..publish(
      MeshIdentity(source: 'mesh', at: now, nodeId: 'a1b2c3d4', name: 'Marta Ruiz', keyFingerprint: '7F3A-C21E'),
    )
    ..publish(MeshPeers(source: 'mesh', at: now, count: 3))
    ..publish(MeshLink(source: 'mesh', at: now, transport: 'lora', connected: true, detail: 'Nodo Meshtastic 3f2a'))
    ..publish(
      Alert(
        source: 'intel',
        at: now.subtract(const Duration(minutes: 12)),
        ruleId: 'storm',
        level: AlertLevel.warning,
        title: 'La presión cae rápido',
        body: '−3,4 hPa en 3 h: posible tormenta en 6–12 h. Busca refugio.',
        confidence: 0.8,
      ),
    );
  // Excursión de ejemplo en Cabo de Gata (Almería): ~4 km tierra adentro.
  const camp = GeoPoint(36.7705, -2.1045);
  final track = [
    for (var i = 0; i <= 60; i++)
      GeoPoint(camp.lat + i * 0.00052 + 0.0009 * sin(i / 6), camp.lon + i * 0.00026 + 0.0012 * sin(i / 9) * cos(i / 4)),
  ];
  bus
    ..publish(TrackChanged(source: 'navigation', at: now, points: track, lengthM: 4230))
    ..publish(LocationFix(source: 'navigation', at: now, point: track.last, accuracyM: 7))
    ..publish(
      HeadingChanged(
        source: 'compass',
        at: now,
        deg: (Geo.bearingDeg(track.last, camp) + 35) % 360, // mira 35° a la derecha del camino
        declinationDeg: 0.9,
        trueNorth: true,
        accuracyDeg: 8,
      ),
    )
    ..publish(
      WaypointsChanged(
        source: 'navigation',
        at: now,
        waypoints: [
          Waypoint(id: 'c', kind: WaypointKind.camp, name: 'Campamento', point: camp, at: now),
          Waypoint(
            id: 'v',
            kind: WaypointKind.vehicle,
            name: 'Coche',
            point: const GeoPoint(36.7672, -2.1110),
            at: now,
          ),
          Waypoint(id: 'w', kind: WaypointKind.water, name: 'Fuente', point: track[34], at: now),
        ],
      ),
    );
  if (!messages) return;
  var i = 0;
  for (final (from, text, out, hops) in [
    ('Leo', 'Llegamos al refugio de arriba. Hay sitio para todos.', false, 2),
    ('Marta Ruiz', 'Perfecto, salimos en 10 min.', true, 0),
    ('Ana', 'Ojo, el puente del río está cortado. Id por la pista.', false, 3),
    ('Marta Ruiz', 'Recibido. Estoy bien', true, 0),
  ]) {
    bus.publish(
      MeshMessage(
        source: 'mesh',
        at: now.subtract(Duration(minutes: 9 - 3 * i)),
        id: 'm${i++}',
        fromNode: out ? 'a1b2c3d4' : 'x$i',
        fromName: from,
        text: text,
        hops: hops,
        outgoing: out,
      ),
    );
  }
}

/// Foto del mundo de ejemplo para la pestaña Mundo (datos inventados).
void _feedWorld(ModuleHost host) {
  final now = _now;
  WorldItem w(
    String id,
    WorldHazard h,
    WorldLevel l,
    String title,
    String place,
    double lat,
    double lon,
    int minutesAgo, {
    WorldChange change = WorldChange.none,
    String detail = '',
    double? km,
  }) => WorldItem(
    id: id,
    feed: id.split(':').first,
    hazard: h,
    level: l,
    title: title,
    place: place,
    point: GeoPoint(lat, lon),
    at: now.subtract(Duration(minutes: minutesAgo)),
    change: change,
    detail: detail,
    distanceKm: km,
  );
  // Alerta temprana de ejemplo: un país con evacuación, cielo cerrado y apuestas
  // al alza; otro con la moneda hundiéndose; y dos indicios sueltos.
  WorldItem e(
    String id,
    String feed,
    String cc,
    WorldLevel l,
    String title, {
    int hoursAgo = 6,
    Claim claim = Claim.fact,
    Verification v = Verification.confirmed,
    double lat = 53.5,
    double lon = 28.0,
  }) => WorldItem(
    id: id,
    feed: feed,
    hazard: WorldHazard.unrest,
    level: l,
    title: title,
    at: now.subtract(Duration(hours: hoursAgo)),
    point: GeoPoint(lat, lon),
    country: cc,
    claim: claim,
    verification: v,
    change: hoursAgo < 12 ? WorldChange.fresh : WorldChange.none,
  );
  final early = [
    e('state:BY:od', 'state', 'BY', WorldLevel.high, 'EE. UU. evacúa a su personal de Bielorrusia', hoursAgo: 5),
    e('easa:czib-2026-11', 'easa', 'BY', WorldLevel.high, 'Espacio aéreo de riesgo: Bielorrusia', hoursAgo: 30),
    e(
      'poly:1',
      'poly',
      'BY',
      WorldLevel.elevated,
      '«Russia x Belarus military action against an EU country by March?» 34 % (+14 en 7 días)',
      hoursAgo: 2,
      claim: Claim.forecast,
      v: Verification.unverified,
    ),
    e('fx:TRY', 'fx', 'TR', WorldLevel.high, 'Se hunde la moneda de Turquía: −12 % en 9 días', hoursAgo: 20, lat: 39, lon: 35),
    e('state:TR', 'state', 'TR', WorldLevel.elevated, 'EE. UU.: no viajar a Turquía', hoursAgo: 40, lat: 39, lon: 35),
    WorldItem(
      id: 'kev:week',
      feed: 'kev',
      hazard: WorldHazard.signal,
      level: WorldLevel.elevated,
      title: 'Más ciberataques de lo normal: 19 fallos explotados nuevos en 7 días',
      at: now.subtract(const Duration(hours: 9)),
      claim: Claim.signal,
      verification: Verification.provisional,
    ),
    WorldItem(
      id: 'wiki:fear:es',
      feed: 'wiki',
      hazard: WorldHazard.signal,
      level: WorldLevel.low,
      title: 'Más gente de lo normal lee sobre refugio antiaéreo, yoduro de potasio…',
      at: now.subtract(const Duration(hours: 14)),
      claim: Claim.signal,
      verification: Verification.provisional,
    ),
  ];
  early.add(
    WorldItem(
      id: 'home:BE:pensions',
      feed: 'home',
      hazard: WorldHazard.signal,
      level: WorldLevel.elevated,
      title: 'La prensa de Bélgica habla de pensiones ×2,4 de lo normal',
      at: now.subtract(const Duration(hours: 3)),
      claim: Claim.signal,
      verification: Verification.unverified,
      country: 'BE',
      url: 'https://api.gdeltproject.org/api/v2/doc/doc?query=pension&mode=ArtList&format=html',
      refs: [SourceRef(name: 'lesoir.be', url: 'https://www.lesoir.be/', at: now.subtract(const Duration(hours: 5)))],
    ),
  );
  const here = GeoPoint(40.42, -3.70);
  final sets = Foresight.evaluate(early, now, here: here);
  host.bus.publish(
    WorldSnapshot(
      source: 'osint',
      at: now,
      hypotheses: sets,
      family: Foresight.family(early, sets),
      home: (code: 'BE', name: 'Bélgica'),
      calibration: Backtest.runAll(),
      impacts: Impact.evaluate(early, sets, 'BE', now, feedName: (f) => f.toUpperCase()),
      discoveries: [
        DiscoveredLink(
          a: 'ioda:BY',
          b: 'kev:week',
          aLabel: 'Cortes de internet en Bielorrusia',
          bLabel: 'Ciberataques nuevos (7 días)',
          lagDays: 3,
          r: 0.52,
          n: 120,
          q: 0.004,
          discoveredAt: now.subtract(const Duration(days: 40)),
          status: PatternStatus.confirmed,
          explanation: 'Conflicto cerca de la UE → Oleada de ciberataques',
        ),
        DiscoveredLink(
          a: 'wiki:fear:es',
          b: 'fx:PLN',
          aLabel: 'Búsquedas de miedo en Wikipedia (es)',
          bLabel: 'Moneda de Polonia',
          lagDays: 6,
          r: 0.41,
          n: 150,
          q: 0.02,
          discoveredAt: now.subtract(const Duration(days: 2)),
        ),
      ],
      checkedAt: now.subtract(const Duration(minutes: 4)),
      nextCheckAt: now.add(const Duration(minutes: 11)),
      index: 41,
      trend: WorldTrend.worse,
      here: here,
      items: [
        ...early,
        w(
          'cap:1',
          WorldHazard.wind,
          WorldLevel.elevated,
          'Aviso de vientos de nivel amarillo',
          'Metropolitana y Henares',
          40.45,
          -3.55,
          -1500,
          km: 0,
          detail:
              'Desde sáb 19/12 11:00 hasta sáb 19/12 18:59. Rachas máximas: 70 km/h. Viento de oeste y suroeste. '
              'Esté atento. (AEMET. Agencia Estatal de Meteorología)',
        ),
        w(
          'cap:2',
          WorldHazard.snow,
          WorldLevel.elevated,
          'Aviso de nevadas de nivel amarillo',
          'Sierra de Madrid',
          40.85,
          -3.90,
          -600,
          km: 21,
        ),
        w('emsc:q', WorldHazard.earthquake, WorldLevel.low, 'Terremoto M3,1', 'Central Spain', 40.1, -3.2, 300, km: 55),
        w(
          'gdacs:EQ:1',
          WorldHazard.earthquake,
          WorldLevel.critical,
          'Terremoto · Indonesia',
          'Indonesia',
          -7.6,
          110.4,
          38,
          change: WorldChange.fresh,
          detail: 'Magnitud 7,4 a 10 km. Alerta roja de la ONU.',
        ),
        w(
          'gdacs:TC:2',
          WorldHazard.cyclone,
          WorldLevel.high,
          'Ciclón tropical · Filipinas',
          'Filipinas',
          13.1,
          125.8,
          300,
          change: WorldChange.escalated,
        ),
        w(
          'swpc:Gf',
          WorldHazard.space,
          WorldLevel.high,
          'Prevista tormenta geomagnética G3',
          'Todo el planeta',
          64.0,
          -20.0,
          90,
        ),
        w('gdacs:FL:3', WorldHazard.flood, WorldLevel.high, 'Inundación · Mozambique', 'Mozambique', -19.8, 34.8, 2900),
        w('usgs:a', WorldHazard.earthquake, WorldLevel.elevated, 'Terremoto M6,1', 'Costa de Chile', -31.2, -71.9, 140),
        w('eonet:v', WorldHazard.volcano, WorldLevel.low, 'Volcán Etna', 'Italia', 37.7, 15.0, 1800),
        w('usgs:b', WorldHazard.earthquake, WorldLevel.low, 'Terremoto M4,8', 'Islas Kuriles', 46.5, 152.1, 400),
        w('usgs:c', WorldHazard.earthquake, WorldLevel.low, 'Terremoto M4,6', 'Tonga', -20.1, -174.3, 600),
      ],
      pulse: const WorldPulse(
        ratio: 1.6,
        level: WorldLevel.elevated,
        bars: [1.0, 1.1, 0.9, 1.0, 1.05, 0.95, 1.0, 1.1, 1.2, 1.3, 1.45, 1.6],
      ),
      headlines: [
        WorldHeadline(
          title: 'Evacuadas miles de personas tras el terremoto en Java',
          url: 'https://ejemplo.es/1',
          at: now.subtract(const Duration(minutes: 25)),
          domain: 'ejemplo.es',
        ),
        WorldHeadline(
          title: 'El tifón gana fuerza antes de tocar tierra',
          url: 'https://ejemplo.com/2',
          at: now.subtract(const Duration(minutes: 70)),
          domain: 'ejemplo.com',
        ),
        WorldHeadline(
          title: 'Alerta por tormenta solar: posibles fallos de GPS',
          url: 'https://ejemplo.mx/3',
          at: now.subtract(const Duration(hours: 3)),
          domain: 'ejemplo.mx',
        ),
      ],
      feeds: const [
        WorldFeedStatus(id: 'gdacs', name: 'GDACS · ONU y UE', ok: true, count: 3),
        WorldFeedStatus(id: 'usgs', name: 'USGS · terremotos', ok: true, count: 14),
        WorldFeedStatus(id: 'eonet', name: 'NASA EONET · satélite', ok: true, count: 6),
        WorldFeedStatus(id: 'swpc', name: 'NOAA · clima espacial', ok: true, count: 1),
        WorldFeedStatus(id: 'gdelt', name: 'GDELT · prensa mundial', ok: false, error: 'No responde'),
        WorldFeedStatus(id: 'cap', name: 'Avisos oficiales de tu zona', ok: true, count: 2),
        WorldFeedStatus(id: 'emsc', name: 'EMSC · terremotos cerca', ok: true, count: 1),
        WorldFeedStatus(id: 'firms', name: 'NASA FIRMS · fuegos cerca', ok: true, count: 0),
      ],
    ),
  );
}

final _frame = GlobalKey();

/// Teselas reales del IGN guardadas en tool/screenshots/tiles (por el SHA-1 de la URL):
/// las capturas no dependen de la red. Las que falten se apuntan en faltan.txt y
/// tool/screenshots/get_tiles.py las descarga.
Future<Uint8List> _ignTile(String url) async {
  if (url == Osm.tileJson) throw const TileError('sin red en las capturas'); // la plantilla de respaldo
  final name = sha1.convert(utf8.encode(url)).toString().substring(0, 16);
  final f = File('tool/screenshots/tiles/$name.${url.contains('openfreemap') ? 'pbf' : 'jpg'}');
  if (f.existsSync()) return f.readAsBytesSync();
  File('tool/screenshots/tiles/faltan.txt').writeAsStringSync('$name $url\n', mode: FileMode.append);
  throw const TileError('tesela de captura sin guardar');
}

/// Deja terminar la E/S real (leer fotos del libro, decodificarlas), que el reloj falso de los
/// tests no avanza.
Future<void> _settleIo(WidgetTester t) async {
  for (var i = 0; i < 40; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

void main() {
  late PackLibrary packs;
  late WorldMap world;
  late PlantBook plants;
  late BookLibrary books;
  setUpAll(() async {
    await _loadFonts();
    world = WorldMap.parse(File('assets/map/world.cwm').readAsBytesSync());
    WorldMapAsset.preload(world);
    // Paquete de zona real (tool/trailpack) para la excursión de ejemplo.
    final dir = Directory.systemTemp.createTempSync('packs');
    File('test/fixtures/cabo_de_gata.cwp').copySync('${dir.path}/cabo_de_gata.cwp');
    packs = PackLibrary(directory: () async => dir);
    await packs.load();
    // El relieve sombreado se calcula aparte: aquí, antes de las capturas.
    for (final m in packs.maps) {
      if (m.terrain case final g?) {
        await ReliefImage.obtain(g, dark: false);
        await ReliefImage.obtain(g, dark: true);
      }
    }
    plants = PlantBook.fromAssets(
      plants: File('assets/saber/plantas.json').readAsStringSync(),
      poisons: File('assets/saber/venenosas.json').readAsStringSync(),
      keys: File('assets/saber/reconocer.json').readAsStringSync(),
    );
    SaberScreen.preload(plants);
    // Biblioteca: el manual instalado y la Wikipedia médica descargada a medias.
    final lib = Directory.systemTemp.createTempSync('biblioteca');
    File('test/fixtures/manual_mini.zim').copySync('${lib.path}/centinela_supervivencia.zim');
    // Fotos reales de unas pocas especies (tool/saber/build_fotos.py --solo).
    // Las fotos (tool/saber/build_fotos.py) no están en el repositorio: si faltan, las
    // capturas de plantas salen sin foto y las demás igual.
    final photos = File('test/fixtures/fotos_capturas.zim');
    if (photos.existsSync()) photos.copySync('${lib.path}/${PlantPhotos.bookId}.zim');
    File('${lib.path}/wikipedia_es_medicine.zim.part').openSync(mode: FileMode.write)
      ..truncateSync(64 << 20) // disperso: no ocupa disco
      ..closeSync();
    books = BookLibrary(directory: () async => lib);
    await books.load();
    TileCache.shared = TileCache(dir: () async => null, fetch: _ignTile);
    OfflineAreas.shared = OfflineAreas(dir: () async => null);
  });

  Future<void> shot(
    WidgetTester tester,
    String name,
    HomeTab tab, {
    double height = 844,
    bool paused = false, // enciende Radar y Grupo, en pausa en la app
    bool messages = true,
    bool dark = false,
    MapBase base = MapBase.topo,
    bool grid = false,
    void Function(ModuleHost host)? feed,
    Future<void> Function(WidgetTester)? before,
  }) async {
    // Caché y zonas nuevas en cada captura: los futuros de otra prueba se quedan en su
    // reloj falso y no terminarían nunca.
    TileCache.shared = TileCache(dir: () async => null, fetch: _ignTile);
    OfflineAreas.shared = OfflineAreas(dir: () async => null);
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'map.base': base.name, 'map.grid': grid});
    tester.view.physicalSize = Size(390 * 2, height * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    addTearDown(() => Ui.use(Palette.light));
    final appearance = Appearance(persist: false);
    await appearance.set(dark ? AppearanceMode.dark : AppearanceMode.light);
    final host = _host();
    await tester.pumpWidget(
      RepaintBoundary(
        key: _frame, // incluye hojas y diálogos, que van encima de la página
        child: AppearanceScope(
          appearance: appearance,
          builder: (_) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: HomePage(
              host: host,
              initialTab: tab,
              packs: packs,
              books: books,
              now: () => _now,
              radar: paused,
              group: paused,
              map: true, // la pestaña está quitada, pero su código se sigue probando
            ),
          ),
        ),
      ),
    );
    await tester.pump(); // arranque de módulos
    _feed(host, messages: messages);
    _feedWorld(host);
    feed?.call(host);
    await tester.pumpAndSettle();
    if (before != null) await before(tester);
    // Las teselas del mapa se decodifican fuera del reloj falso.
    if (tab == HomeTab.map || tab == HomeTab.intel) {
      for (var i = 0; i < 16; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump();
      }
    }
    debugDisableShadows = false; // sombras reales en las capturas
    await tester.pumpAndSettle();
    await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/$name.png'));
    debugDisableShadows = true; // flutter_test exige dejarlo como estaba
  }

  // Hoy y lo que cuelga de él, con situaciones inventadas (SituationDemo).
  void calm(ModuleHost h) => h.bus.publish(SituationDemo.board(_now, weak: [SituationDemo.rumour(_now)]));
  void busy(ModuleHost h) => h.bus.publish(
    SituationDemo.board(
      _now,
      situations: [SituationDemo.storm(_now), SituationDemo.cables(_now), SituationDemo.simple(_now, 1)],
      weak: [SituationDemo.rumour(_now)],
      blind: {SituationDomain.energy},
    ),
  );
  void act(ModuleHost h) => h.bus.publish(
    SituationDemo.board(_now, situations: [SituationDemo.plume(_now), SituationDemo.cables(_now)]),
  );
  Future<void> tapText(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).first);
    await t.pumpAndSettle();
    await t.tap(find.text(text).first);
    await t.pumpAndSettle();
  }

  testWidgets('hoy: nada que hacer', (t) => shot(t, '10_hoy_nada', HomeTab.today, feed: calm));
  testWidgets('hoy: preparar y una capa a ciegas', (t) => shot(t, '10b_hoy_preparar', HomeTab.today, feed: busy, height: 2300));
  testWidgets('hoy: actuar', (t) => shot(t, '10c_hoy_actuar', HomeTab.today, feed: act));
  testWidgets('hoy: actuar, oscuro', (t) => shot(t, '10d_hoy_oscuro', HomeTab.today, feed: act, dark: true, height: 1500));
  testWidgets(
    'situación: ficha',
    (t) => shot(
      t,
      '10e_situacion',
      HomeTab.today,
      feed: busy,
      height: 3600,
      before: (t) async {
        await t.tap(find.byKey(const ValueKey('sit:sit:cables')));
        await t.pumpAndSettle();
        expect(find.byType(SituationScreen), findsOneWidget);
      },
    ),
  );
  testWidgets(
    'mensaje a la familia',
    (t) => shot(t, '10f_familia', HomeTab.today, feed: act, before: (t) => tapText(t, 'Avisar a mi familia')),
  );
  testWidgets('preparar', (t) => shot(t, '10g_preparar', HomeTab.prepare, feed: busy, height: 1800));
  testWidgets(
    'aciertos',
    (t) => shot(t, '10h_aciertos', HomeTab.today, feed: busy, height: 2400, before: (t) => tapText(t, '¿Acierta Centinela?')),
  );
  testWidgets(
    'ajustes rápidos',
    (t) => shot(
      t,
      '10i_ajustes',
      HomeTab.today,
      feed: busy,
      height: 1900,
      before: (t) async {
        await t.tap(find.byTooltip('Ajustes rápidos'));
        await t.pumpAndSettle();
      },
    ),
  );

  // Centro de inteligencia: mensajes reales de canales OSINT del 22-12-2026.
  void intel(ModuleHost h) => h.bus.publish(intelFeed(_now));
  testWidgets('intel', (t) => shot(t, '00_intel', HomeTab.intel, feed: intel));
  testWidgets(
    'intel: foco',
    (t) => shot(
      t,
      '00b_intel_foco',
      HomeTab.intel,
      feed: intel,
      before: (t) async {
        await t.tap(find.text('Kremenchuk').first);
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets(
    'intel: mensaje',
    (t) => shot(
      t,
      '00c_intel_mensaje',
      HomeTab.intel,
      feed: intel,
      before: (t) async {
        await t.tap(find.text('Kremenchuk').first);
        await t.pumpAndSettle();
        await t.tap(find.text('3')); // el punto del mapa con los 3 mensajes
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets(
    'intel: canales',
    (t) => shot(
      t,
      '00d_intel_canales',
      HomeTab.intel,
      feed: intel,
      before: (t) async {
        await t.tap(find.byTooltip('Canales'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets('mundo', (t) => shot(t, '0_mundo', HomeTab.world));
  testWidgets('mundo completo', (t) => shot(t, '0b_mundo_completo', HomeTab.world, height: 4200));
  testWidgets('panel', (t) => shot(t, '1_panel', HomeTab.panel, before: _settleIo));
  testWidgets('panel completo', (t) => shot(t, '1b_panel_completo', HomeTab.panel, height: 1760, before: _settleIo));

  /// Negativo = acercar.
  Future<void> zoomOut(WidgetTester t, int times) async {
    for (var i = 0; i < times.abs(); i++) {
      await t.tap(find.byTooltip(times > 0 ? 'Alejar' : 'Acercar'));
      await t.pump();
    }
  }

  testWidgets('mapa: camino de vuelta', (t) => shot(t, '5_mapa_ruta', HomeTab.map, before: (t) => zoomOut(t, 1)));
  testWidgets(
    'mapa: detalle de la zona',
    (t) => shot(t, '5d_mapa_detalle', HomeTab.map, base: MapBase.own, before: (t) => zoomOut(t, -1)),
  );
  /// Llevar el mapa a otro sitio (fuera de la zona del GPS de las capturas).
  Future<void> goTo(WidgetTester t, GeoPoint p, double zoom) async {
    final c = t.widget<WorldMapView>(find.byType(WorldMapView)).controller..following = false;
    c.moveTo(p, zoom: zoom);
    await t.pump();
  }

  testWidgets(
    'mapa: mundial de OpenStreetMap, con zona militar y cuadrícula',
    (t) => shot(
      t,
      '5m_mapa_mundial',
      HomeTab.map,
      base: MapBase.own,
      grid: true,
      before: (t) => goTo(t, const GeoPoint(45.9195, 6.862), 14.6),
    ),
  );
  testWidgets(
    'mapa: mundial de lejos',
    (t) => shot(
      t,
      '5n_mapa_mundial_lejos',
      HomeTab.map,
      base: MapBase.own,
      before: (t) => goTo(t, const GeoPoint(45.90, 6.92), 11.2),
    ),
  );
  /// Un canal público que cita unas coordenadas (lo que sale en el mapa como indicio).
  void channelPost(ModuleHost host) => host.bus.publish(
    VoicesBoard(
      source: 'watch',
      at: _now,
      volume: const {},
      sources: const [],
      topics: [
        VoiceTopic(
          id: 'humo',
          label: 'España',
          headline: 'Columna de humo',
          firstAt: _now,
          lastAt: _now,
          slots: [
            VoiceSlot(
              bloc: Bloc.values.first,
              items: [
                VoiceItem(
                  sourceId: 'canal',
                  sourceName: 'Canal de ejemplo',
                  bloc: Bloc.values.first,
                  kind: WatchSourceKind.values.first,
                  reliability: Reliability.values.first,
                  title: 'Columna de humo negro junto a la autovía en 40.2185, -3.5912',
                  url: 'https://t.me/s/ejemplo/1',
                  at: _now.subtract(const Duration(minutes: 40)),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  testWidgets(
    'mapa: avisos del vigía en su sitio',
    (t) => shot(
      t,
      '5o_mapa_avisos',
      HomeTab.map,
      feed: channelPost,
      before: (t) => goTo(t, const GeoPoint(40.42, -3.62), 8.7),
    ),
  );
  testWidgets(
    'mapa: ficha de un aviso sacado de un canal',
    (t) => shot(
      t,
      '5p_mapa_aviso',
      HomeTab.map,
      feed: channelPost,
      before: (t) async {
        await goTo(t, const GeoPoint(40.42, -3.62), 8.7);
        await t.tap(find.byTooltip('Columna de humo negro junto a la autovía en 40.2185, -3.5912'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets(
    'mapa: capas',
    (t) => shot(
      t,
      '5e_mapa_capas',
      HomeTab.map,
      before: (t) async {
        await t.tap(find.byTooltip('Capas'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets(
    'mapa: satélite con cuadrícula militar',
    (t) => shot(t, '5j_mapa_satelite', HomeTab.map, base: MapBase.satellite, grid: true, before: (t) => zoomOut(t, -1)),
  );
  testWidgets(
    'mapa: topográfico con cuadrícula militar',
    (t) => shot(t, '5l_mapa_militar', HomeTab.map, grid: true),
  );
  testWidgets(
    'mapa: descargar la zona',
    (t) => shot(
      t,
      '5k_mapa_descargar',
      HomeTab.map,
      before: (t) async {
        await t.tap(find.text('Descargar esta zona'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets(
    'mapa: marcar un sitio con el dedo',
    (t) => shot(
      t,
      '5g_mapa_marcar',
      HomeTab.map,
      before: (t) async {
        await zoomOut(t, -1);
        await t.longPressAt(const Offset(195 + 70, 330));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets(
    'mapa: brújula hacia el campamento',
    (t) => shot(
      t,
      '5h_mapa_brujula',
      HomeTab.map,
      before: (t) async {
        await t.tap(find.byTooltip('Brújula'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets(
    'mapa: mis puntos',
    (t) => shot(
      t,
      '5i_mapa_puntos',
      HomeTab.map,
      before: (t) async {
        await t.tap(find.byTooltip('Mis puntos'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets('mapa: región', (t) => shot(t, '5b_mapa_region', HomeTab.map, before: (t) => zoomOut(t, 8)));
  testWidgets('mapa: mundo', (t) => shot(t, '5c_mapa_mundo', HomeTab.map, before: (t) => zoomOut(t, 12)));
  testWidgets('mapa: hospital y farmacias', (t) async {
    // Campohermoso (Níjar): hospital, policlínica y farmacias del paquete de zona.
    t.view.physicalSize = const Size(390 * 2, 520 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Ui.use(Palette.light);
    final cam = MapController()..moveTo(const GeoPoint(36.935, -2.132), zoom: 14.6);
    await t.pumpWidget(
      RepaintBoundary(
        key: _frame,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: WorldMapView(map: world, controller: cam, packs: packs.maps),
        ),
      ),
    );
    await t.pumpAndSettle();
    await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/5f_mapa_emergencias.png'));
  });
  testWidgets(
    'radar, desde la tarjeta Cerca del Panel',
    (t) => shot(
      t,
      '2_radar',
      HomeTab.panel,
      paused: true,
      before: (t) async {
        await t.tap(find.text('Cerca'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets('grupo vacío', (t) => shot(t, '3_grupo', HomeTab.group, messages: false, paused: true));
  testWidgets('grupo con mensajes', (t) => shot(t, '3b_grupo_chat', HomeTab.group, paused: true));
  testWidgets(
    'ajustes del grupo',
    (t) => shot(
      t,
      '3c_grupo_clave',
      HomeTab.group,
      paused: true,
      before: (t) async {
        await t.tap(find.byTooltip('Ajustes del grupo'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField).at(2), 'K7QF-2MXA-9TRD');
      },
    ),
  );
  testWidgets(
    'ajustes y módulos',
    (t) => shot(
      t,
      '4_modulos',
      HomeTab.panel,
      height: 1240,
      before: (t) async {
        await t.tap(find.byTooltip('Ajustes'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets('saber', (t) async {
    // Las fotos de la lista, leídas antes (E/S real) para que la pantalla las tome de la caché.
    final photos = PlantPhotos.of(books);
    await t.runAsync(() => Future.wait(plants.plants.take(8).map((p) => photos.photo(p.photoKey))));
    await shot(t, '7_saber', HomeTab.saber, before: _settleIo);
  });
  testWidgets(
    'saber: biblioteca',
    (t) => shot(
      t,
      '7c_biblioteca',
      HomeTab.saber,
      height: 2400,
      before: (t) async {
        await t.tap(find.text('Abrir biblioteca'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets('saber: ficha de la cicuta', (t) async {
    t.view.physicalSize = const Size(390 * 2, 1500 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Ui.use(Palette.light);
    final cicuta = plants.plants.firstWhere((p) => p.scientific.startsWith('Conium'));
    await t.pumpWidget(
      RepaintBoundary(
        key: _frame,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: PlantScreen(plant: cicuta),
        ),
      ),
    );
    await t.pumpAndSettle();
    debugDisableShadows = false;
    await t.pumpAndSettle();
    await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/7b_saber_cicuta.png'));
    debugDisableShadows = true;
  });

  testWidgets('saber: ficha de la oronja verde, con foto', (t) async {
    t.view.physicalSize = const Size(390 * 2, 1500 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Ui.use(Palette.light);
    final oronja = plants.plants.firstWhere((p) => p.scientific.startsWith('Amanita phalloides'));
    final photos = PlantPhotos.of(books);
    await t.runAsync(() => photos.photo(oronja.photoKey)); // E/S real, fuera del reloj falso
    await t.pumpWidget(
      RepaintBoundary(
        key: _frame,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: PlantScreen(plant: oronja, photos: photos),
        ),
      ),
    );
    await _settleIo(t);
    debugDisableShadows = false;
    await t.pumpAndSettle();
    await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/7d_saber_oronja.png'));
    debugDisableShadows = true;
  });

  Future<void> page(WidgetTester t, String name, Widget home, {double height = 1500, bool dark = false}) async {
    t.view.physicalSize = Size(390 * 2, height * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Ui.use(dark ? Palette.dark : Palette.light);
    addTearDown(() => Ui.use(Palette.light));
    await t.pumpWidget(
      RepaintBoundary(
        key: _frame,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: home),
      ),
    );
    await t.pumpAndSettle();
    debugDisableShadows = false;
    await t.pumpAndSettle();
    await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/$name.png'));
    debugDisableShadows = true;
  }

  final safety = Safety.parse(File('assets/saber/seguridad.json').readAsStringSync());
  // Más de 50 KB: rootBundle lo leería en otro isolate, que no avanza con el reloj falso.
  final remedies = Remedies.parse(File('assets/saber/remedios.json').readAsStringSync());
  testWidgets('saber: ficha del cólquico, lista negra y confusión', (t) async {
    final colquico = plants.plants.firstWhere((p) => p.scientific.startsWith('Colchicum'));
    await page(t, '7e_saber_colquico', PlantScreen(plant: colquico, safety: safety), height: 2200);
  });
  testWidgets('saber: pregunta de urgencia', (t) async {
    await page(
      t,
      '7f_pregunta_urgencia',
      AskScreen(
        plants: Future.value(plants),
        initial: 'Se ha comido una seta del monte y vomita',
        safety: Future.value(safety),
        remedies: Future.value(remedies),
      ),
      height: 1800,
    );
  });
  testWidgets('saber: ficha de remedio (EMA)', (t) async {
    await page(
      t,
      '7g_remedio_garganta',
      AskScreen(
        plants: Future.value(plants),
        initial: 'Me duele la garganta y tengo tos seca',
        safety: Future.value(safety),
        remedies: Future.value(remedies),
      ),
      height: 2000,
    );
  });
  testWidgets('saber: ficha del romero con sus remedios', (t) async {
    final romero = plants.plants.firstWhere((p) => p.scientific.startsWith('Rosmarinus officinalis'));
    await page(t, '7i_saber_romero', PlantScreen(plant: romero, safety: safety, remedies: remedies), height: 2300);
  });
  testWidgets('oscuro: ficha del romero', (t) async {
    final romero = plants.plants.firstWhere((p) => p.scientific.startsWith('Rosmarinus officinalis'));
    await page(
      t,
      '6g_oscuro_romero',
      PlantScreen(plant: romero, safety: safety, remedies: remedies),
      height: 1500,
      dark: true,
    );
  });
  testWidgets('saber: fichas filtradas para un niño', (t) async {
    await page(
      t,
      '7h_remedio_nino',
      AskScreen(
        plants: Future.value(plants),
        initial: 'Mi hijo de 5 años tiene diarrea',
        safety: Future.value(safety),
        remedies: Future.value(remedies),
      ),
      height: 2350,
    );
  });

  // Tema oscuro.
  testWidgets('oscuro: mundo', (t) => shot(t, '6e_oscuro_mundo', HomeTab.world, dark: true));
  testWidgets('oscuro: panel', (t) => shot(t, '6_oscuro_panel', HomeTab.panel, dark: true, before: _settleIo));
  testWidgets('oscuro: mapa', (t) => shot(t, '6b_oscuro_mapa', HomeTab.map, dark: true, before: (t) => zoomOut(t, 1)));
  testWidgets('oscuro: grupo', (t) => shot(t, '6c_oscuro_grupo', HomeTab.group, dark: true, paused: true));
  testWidgets(
    'oscuro: ajustes',
    (t) => shot(
      t,
      '6d_oscuro_modulos',
      HomeTab.panel,
      height: 1240,
      dark: true,
      before: (t) async {
        await t.tap(find.byTooltip('Ajustes'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets('oscuro: saber', (t) => shot(t, '6f_oscuro_saber', HomeTab.saber, dark: true, before: _settleIo));

  // Satélite sin cuenta, con teselas falsas (paisaje con una quemada en las
  // escenas «después»): para revisar el diseño sin red.
  group('satélite', () {
    late TileCache shared;
    setUp(() {
      shared = TileCache.shared;
      TileCache.shared = TileCache(dir: () async => null, fetch: FakeTiles().call);
    });
    tearDown(() => TileCache.shared = shared);

    final event = DateTime.utc(2026, 12, 12);
    final night = FakeTiles.png(
      256,
      256,
      (x, y) => ((x * 7 + y * 13) % 97 == 0 || (x - 128).abs() + (y - 128).abs() < 18) ? (250, 214, 120) : (6, 10, 28),
    );
    SatService service() => SatService(
      net: FakeWatchNet({'https://gibs.earthdata.nasa.gov': night}),
      keys: UserKeys(MemorySecretStore()),
      units: MemoryPuStore(),
      clock: () => _now,
    );
    Future<SatPair> pairs(SatView v, {bool clouds = false}) async => v == SatView.radar
        ? SatPair(
            before: SatScene(
              day: DateTime.utc(2026, 12, 6),
              at: DateTime.utc(2026, 12, 6, 16, 32),
              cloud: 0,
              mission: 'Sentinel-1',
              id: 'S1C_BEFORE',
              orbit: 'ascending',
              relOrbit: 102,
            ),
            after: SatScene(
              day: DateTime.utc(2026, 12, 15),
              at: DateTime.utc(2026, 12, 15, 16, 32),
              cloud: 0,
              mission: 'Sentinel-1',
              id: 'S1D_AFTER',
              orbit: 'ascending',
              relOrbit: 102,
            ),
            latest: SatScene(day: DateTime.utc(2026, 12, 15), cloud: 0, mission: 'Sentinel-1', id: 'S1D_AFTER'),
            window: SatWindows.of(event, _now, radar: true),
          )
        : SatPair(
            before: SatScene(
              day: DateTime.utc(2026, 12, 2),
              at: DateTime.utc(2026, 12, 2, 9, 40),
              cloud: 18,
              mission: 'Sentinel-2',
              id: 'S2A_BEFORE',
              local: 0,
            ),
            after: clouds
                ? null
                : SatScene(
                    day: DateTime.utc(2026, 12, 15),
                    at: DateTime.utc(2026, 12, 15, 9, 50),
                    cloud: 64,
                    mission: 'Sentinel-2',
                    id: 'S2B_AFTER',
                    local: 0,
                  ),
            issue: clouds ? ImageryIssue.clouds : null,
            checked: clouds ? 6 : 3,
            latest: SatScene(day: DateTime.utc(2026, 12, 16), cloud: 92, mission: 'Sentinel-2', id: 'S2C_LAST'),
            window: SatWindows.of(event, _now),
          );

    Future<void> satShot(
      WidgetTester t,
      String name,
      Widget home, {
      double height = 1750,
      Future<void> Function(WidgetTester)? before,
    }) async {
      t.view.physicalSize = Size(390 * 2, height * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      Ui.use(Palette.light);
      await t.pumpWidget(
        RepaintBoundary(
          key: _frame,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: home),
        ),
      );
      await _settleIo(t);
      if (before != null) {
        await before(t);
        await _settleIo(t);
      }
      debugDisableShadows = false;
      await t.pump();
      await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/$name.png'));
      debugDisableShadows = true;
    }

    Widget sheet({bool clouds = false}) => Scaffold(
      body: SatelliteSheet(
        name: 'Prva Iskra (Barič)',
        lat: 44.70,
        lon: 20.30,
        event: event,
        now: _now,
        service: service(),
        pairs: (v) => pairs(v, clouds: clouds),
      ),
    );

    Future<void> chip(WidgetTester t, String label) async {
      await t.tap(find.text(label));
      await t.pump();
    }

    testWidgets('satélite: color real antes y después', (t) => satShot(t, '8_satelite_color', sheet()));
    testWidgets(
      'satélite: vegetación (NDVI)',
      (t) => satShot(t, '8b_satelite_ndvi', sheet(), before: (t) => chip(t, 'Vegetación (NDVI)')),
    );
    testWidgets(
      'satélite: radar',
      (t) => satShot(t, '8c_satelite_radar', sheet(), before: (t) => chip(t, 'Radar (a través de nubes)')),
    );
    testWidgets('satélite: todo nublado', (t) => satShot(t, '8d_satelite_nubes', sheet(clouds: true), height: 1300));
    Widget world() => WorldMapScreen(
      lat: 50.2,
      lon: 18.0,
      zoom: 5,
      now: _now,
      keys: UserKeys(MemorySecretStore({'esri': 'x'})),
      markers: const [
        MapMarker(lat: 44.70, lon: 20.30, label: 'Prva Iskra'),
        MapMarker(lat: 54.69, lon: 25.28, label: 'Vilna', color: Color(0xFFD98A0B)),
        MapMarker(lat: 50.45, lon: 30.52, label: 'Kiev'),
      ],
      here: (50.85, 4.35),
    );
    testWidgets('mundo: mapa del satélite', (t) => satShot(t, '8e_mundo_satelite', world(), height: 844));
    testWidgets(
      'mundo: capas del mapa',
      (t) => satShot(
        t,
        '8f_mundo_capas',
        world(),
        height: 844,
        before: (t) async {
          await t.tap(find.byTooltip('Capas del mapa'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
        },
      ),
    );
  });

  // Vigía por satélite con un tablero de ejemplo y teselas falsas: en el
  // «después» del radar de Kamenka sale una mancha brillante justo en las
  // celdas que marca el cambio (al noroeste del recuadro).
  group('vigía por satélite', () {
    late TileCache shared;
    setUp(() {
      shared = TileCache.shared;
      final tiles = FakeTiles(burnLat: 60.988, burnLon: 29.027, burnKm: 0.75);
      TileCache.shared = TileCache(dir: () async => null, fetch: tiles.call);
    });
    tearDown(() => TileCache.shared = shared);

    Future<void> imintShot(
      WidgetTester t,
      String name,
      Widget Function(Blackboard board, EventBus bus) home, {
      double height = 1500,
      Future<void> Function(WidgetTester)? before,
    }) async {
      t.view.physicalSize = Size(390 * 2, height * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      Ui.use(Palette.light);
      final bus = EventBus();
      final board = Blackboard(bus);
      addTearDown(board.dispose);
      bus.publish(imintDemoBoard(_now));
      await t.pumpWidget(
        RepaintBoundary(
          key: _frame,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: home(board, bus)),
        ),
      );
      await _settleIo(t);
      if (before != null) {
        await before(t);
        await _settleIo(t);
      }
      await _settleIo(t);
      debugDisableShadows = false;
      await t.pump();
      await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/$name.png'));
      debugDisableShadows = true;
    }

    Widget site(Blackboard board, EventBus bus) =>
        ImintSiteScreen(board: board, bus: bus, now: () => _now, siteId: imintDemoKamenka);

    testWidgets(
      'vigía por satélite: mapa, filtros y cambios',
      (t) => imintShot(t, '9_imint_centro', (board, bus) => ImintScreen(board: board, bus: bus, now: () => _now), height: 2700),
    );
    testWidgets(
      'vigía por satélite: ficha de un sitio',
      (t) => imintShot(
        t,
        '9b_imint_sitio',
        site,
        height: 1700,
        // El deslizador casi a la izquierda: se ve el «después» sobre las celdas que cambiaron.
        before: (t) async {
          await t.tapAt(t.getTopLeft(find.byType(BeforeAfter)) + const Offset(14, 80));
          await t.pump();
        },
      ),
    );
    testWidgets(
      'vigía por satélite: explicación y segunda opinión',
      (t) => imintShot(
        t,
        '9c_imint_explicacion',
        site,
        height: 1500,
        before: (t) async {
          await t.ensureVisible(find.byKey(const ValueKey('imint-x:movil')));
          await t.pump();
        },
      ),
    );
    testWidgets(
      'vigía por satélite: tarjeta en el centro de inteligencia',
      (t) => imintShot(t, '9d_imint_tarjeta', (board, bus) => IntelHubScreen(board: board, bus: bus, now: () => _now), height: 844),
    );
  });

  // Alta resolución con una imagen sintética de un aeródromo (plataforma gris
  // con aviones blancos, helicópteros y camiones) y sus recuadros: el visor,
  // la ficha del sitio, el informe y las zonas activas.
  group('alta resolución', () {
    late Directory dir;
    late List<VhrImage> images;
    late TileCache shared;
    setUpAll(() {
      dir = Directory.systemTemp.createTempSync('vhr-capturas');
      images = vhrDemoImages(dir, size: 1024);
    });
    tearDownAll(() => dir.deleteSync(recursive: true));
    setUp(() {
      shared = TileCache.shared;
      TileCache.shared = TileCache(dir: () async => null, fetch: FakeTiles().call);
    });
    tearDown(() => TileCache.shared = shared);

    Future<void> vhrShot(
      WidgetTester t,
      String name,
      Widget Function(Blackboard board, EventBus bus) home, {
      double height = 844,
      VhrBoard? hub,
      Future<void> Function(WidgetTester)? before,
    }) async {
      t.view.physicalSize = Size(390 * 2, height * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      Ui.use(Palette.light);
      final bus = EventBus();
      final board = Blackboard(bus);
      addTearDown(board.dispose);
      bus
        ..publish(
          imintDemoBoard(
            _now,
            extraSites: vhrDemoUserSites,
            active: vhrDemoActive(_now),
            lastReport: vhrDemoReport(_now),
            counts: vhrDemoCounts(_now),
          ),
        )
        ..publish(hub ?? vhrDemoHub(_now, images));
      await t.pumpWidget(
        RepaintBoundary(
          key: _frame,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: home(board, bus)),
        ),
      );
      await _settleIo(t);
      if (before != null) {
        await before(t);
        await _settleIo(t);
      }
      await _settleIo(t);
      debugDisableShadows = false;
      await t.pump();
      await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/$name.png'));
      debugDisableShadows = true;
    }

    testWidgets(
      'alta resolución: visor con recuadros',
      (t) => vhrShot(
        t,
        '9e_vhr_visor',
        (board, bus) =>
            VhrImageScreen(board: board, bus: bus, now: () => _now, image: images.first, siteName: 'Smuravyevo'),
        hub: vhrDemoHub(_now, images, reviewed: false),
      ),
    );
    testWidgets(
      'alta resolución: sección del sitio',
      (t) => vhrShot(
        t,
        '9f_vhr_sitio',
        (board, bus) => ImintSiteScreen(board: board, bus: bus, now: () => _now, siteId: vhrDemoSite),
        height: 1900,
        before: (t) async {
          await t.scrollUntilVisible(find.byKey(const ValueKey('vhr-section')), 500, scrollable: find.byType(Scrollable).first);
          await t.pump();
          await t.ensureVisible(find.byKey(const ValueKey('vhr-section')));
          await t.pump();
          await t.drag(find.byType(ListView).first, const Offset(0, 70));
          await t.pump();
        },
      ),
    );
    testWidgets(
      'alta resolución: informe',
      (t) => vhrShot(
        t,
        '9g_informe',
        (board, bus) => ImintReportScreen(board: board, bus: bus, now: () => _now, report: vhrDemoReport(_now)),
        height: 3600,
      ),
    );
    testWidgets(
      'alta resolución: zonas activas y sitios propios',
      (t) => vhrShot(t, '9h_zonas', (board, bus) => ImintZonesScreen(board: board, bus: bus, now: () => _now), height: 1100),
    );
  });
}
