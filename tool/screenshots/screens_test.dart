// Capturas de las pantallas con datos de ejemplo y fuentes reales.
// No forma parte de la batería normal de tests. Para regenerarlas:
//   flutter test tool/screenshots --update-goldens
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:centinela/app/advice_done.dart';
import 'package:centinela/app/eyes/eyes.dart';
import 'package:centinela/app/first_run.dart';
import 'package:centinela/app/home_page.dart';
import 'package:centinela/app/home_slots.dart';
import 'package:centinela/app/keys/user_keys.dart';
import 'package:centinela/app/library/downloads.dart';
import 'package:centinela/app/library/library.dart';
import 'package:centinela/app/library/plant_photos.dart';
import 'package:centinela/app/map/map_packs.dart';
import 'package:centinela/app/offline_kit.dart';
import 'package:centinela/app/sat/photo_tiles.dart';
import 'package:centinela/app/sat/sat_photo.dart';
import 'package:centinela/app/sat/sat_service.dart';
import 'package:centinela/app/screens/ailment_screens.dart';
import 'package:centinela/app/screens/chat_screen.dart';
import 'package:centinela/app/screens/downloads_screen.dart';
import 'package:centinela/app/screens/garden_screen.dart';
import 'package:centinela/app/screens/imint_reports.dart';
import 'package:centinela/app/screens/imint_zones.dart';
import 'package:centinela/app/screens/intel_hub.dart';
import 'package:centinela/app/screens/manual_screen.dart';
import 'package:centinela/app/screens/photo_screen.dart';
import 'package:centinela/app/screens/plant_screen.dart';
import 'package:centinela/app/screens/remedy_card.dart';
import 'package:centinela/app/screens/saber_screen.dart';
import 'package:centinela/app/screens/satellite_sheet.dart';
import 'package:centinela/app/screens/skill_screens.dart';
import 'package:centinela/app/screens/survival_screen.dart';
import 'package:centinela/app/screens/vhr_image.dart';
import 'package:centinela/app/screens/video_screens.dart';
import 'package:centinela/app/screens/watch_imint.dart';
import 'package:centinela/app/ui/appearance.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/ai.dart';
import 'package:centinela/core/atlas.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/central.dart';
import 'package:centinela/core/depot.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/plants.dart';
import 'package:centinela/core/remedies.dart';
import 'package:centinela/core/saber/ailments.dart';
import 'package:centinela/core/saber/docs.dart';
import 'package:centinela/core/saber/garden.dart';
import 'package:centinela/core/saber/guides.dart';
import 'package:centinela/core/saber/label.dart';
import 'package:centinela/core/saber/manuals.dart';
import 'package:centinela/core/saber/plant_eye.dart';
import 'package:centinela/core/saber/videos.dart';
import 'package:centinela/core/safety.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/vhr.dart';
import 'package:centinela/modules/osint/engine/casebook.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/foresight.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test/support/brain_demo.dart';
import '../../test/support/now_demo.dart';
import '../../test/support/fake_tiles.dart';
import '../../test/support/imint_demo.dart';
import '../../test/support/situation_demo.dart';
import '../../test/support/vhr_demo.dart';
import 'intel_fixture.dart';

class _Eyes extends Eyes {
  const _Eyes({this.sight = const PlantSight(PlantVerdict.none, []), this.text = ''});
  final PlantSight sight;
  final String text;

  @override
  Future<File?> lost() async => null;
  @override
  Future<PlantSight> plant(List<File> photos, {PlantBook? book, Safety? safety}) async => sight;
  @override
  Future<LabelRead> label(File photo) async => LabelReader.read(text);
  @override
  Future<Uint8List> small(File photo) async => Uint8List(4);
}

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
    _Demo('compass', 'Brújula', 'Norte real con el magnetómetro. Solo se enciende mientras se mira.'),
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

/// Deja terminar la E/S real (leer fotos del libro, decodificarlas), que el reloj falso de los
/// tests no avanza.
Future<void> _settleIo(WidgetTester t) async {
  for (var i = 0; i < 40; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

void main() {
  late PlantBook plants;
  late BookLibrary books;
  setUpAll(() async {
    await _loadFonts();
    plants = PlantBook.fromAssets(
      plants: File('assets/saber/plantas.json').readAsStringSync(),
      poisons: File('assets/saber/venenosas.json').readAsStringSync(),
      keys: File('assets/saber/reconocer.json').readAsStringSync(),
      belgium: utf8.decode(gzip.decode(File('assets/saber/belgica.json.gz').readAsBytesSync())),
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
    TileCache.shared = TileCache(dir: () async => null, fetch: FakeTiles().call);
  });

  Future<void> shot(
    WidgetTester tester,
    String name,
    HomeTab tab, {
    double height = 844,
    double width = 390,
    FirstRunState first = FirstRunState.done,
    bool paused = false, // enciende Radar y Grupo, en pausa en la app
    bool messages = true,
    bool dark = false,
    void Function(ModuleHost host)? feed,
    Future<void> Function(WidgetTester)? before,
  }) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    AdviceDone.reset();
    tester.view.physicalSize = Size(width * 2, height * 2);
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
              books: books,
              now: () => _now,
              radar: paused,
              group: paused,
              tapped: () async => null,
              firstRun: () async => first,
              slots: HomeSlots(saveBackup: (_) async => '', restoreBackup: (_) async => ''),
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

  /// La portada con la inteligencia activa: lo que se ve cada día.
  void smart(ModuleHost h) {
    busy(h);
    h.bus
      ..publish(BrainDemo.digest(_now))
      ..publish(BrainDemo.threats(_now))
      ..publish(BrainDemo.analysis(_now))
      ..publish(BrainDemo.forecasts(_now))
      ..publish(BrainDemo.state(_now, BrainPhase.working, line: 'Leyendo 214 titulares'));
  }

  void downloading(ModuleHost h) {
    busy(h);
    h.bus.publish(BrainDemo.state(_now, BrainPhase.downloading, line: 'Faltan 300 MB', progress: 84));
  }

  Future<void> row(WidgetTester t, String text) async {
    await t.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
    await tapText(t, text);
  }

  testWidgets('hoy a 360×800', (t) => shot(t, '10_hoy', HomeTab.today, feed: smart, width: 360, height: 800));
  testWidgets('hoy a 360×800, oscuro', (t) => shot(t, '10b_hoy_oscuro', HomeTab.today, feed: smart, width: 360, height: 800, dark: true));
  testWidgets('hoy: nada que hacer, sin la inteligencia', (t) => shot(t, '10c_hoy_nada', HomeTab.today, feed: calm));
  testWidgets('hoy: descargando la inteligencia', (t) => shot(t, '10d_hoy_descarga', HomeTab.today, feed: downloading, dark: true));
  testWidgets('hoy: actuar', (t) => shot(t, '10e_hoy_actuar', HomeTab.today, feed: act, dark: true));
  testWidgets(
    'hoy: ver más',
    (t) => shot(t, '10f_ver_mas', HomeTab.today, feed: smart, height: 2100, before: (t) => tapText(t, 'Ver más')),
  );
  for (final step in [0, 1, 2]) {
    testWidgets(
      'primeros pasos ${step + 1}',
      (t) => shot(
        t,
        '11_primeros_pasos_${step + 1}',
        HomeTab.today,
        first: FirstRunState.upgraded,
        dark: true,
        width: 360,
        height: 800,
        before: (t) async {
          await _settleIo(t);
          for (var i = 0; i < step; i++) {
            await tapText(t, i == 0 ? 'Ahora no' : 'Siguiente');
          }
        },
      ),
    );
  }
  testWidgets('amenazas', (t) => shot(t, '12_amenazas', HomeTab.threats, feed: smart, height: 1000));
  testWidgets('amenazas, oscuro', (t) => shot(t, '12b_amenazas_oscuro', HomeTab.threats, feed: smart, dark: true, height: 1000));
  testWidgets(
    'amenaza: ficha',
    (t) => shot(
      t,
      '12c_amenaza',
      HomeTab.threats,
      feed: smart,
      dark: true,
      height: 1500,
      before: (t) => tapText(t, 'Cortes de luz por falta de reserva'),
    ),
  );
  testWidgets(
    'pronósticos',
    (t) => shot(t, '12d_pronosticos', HomeTab.threats, feed: smart, before: (t) => row(t, 'Qué hemos dicho y qué ha pasado')),
  );
  testWidgets(
    'situación: ficha con análisis',
    (t) => shot(
      t,
      '13_situacion',
      HomeTab.today,
      feed: smart,
      dark: true,
      height: 5600,
      before: (t) => tapText(t, 'Segundo cable submarino cortado en el Báltico'),
    ),
  );
  testWidgets(
    'mensaje a la familia',
    (t) => shot(t, '13b_familia', HomeTab.today, feed: act, before: (t) => tapText(t, 'Avisar a mi familia')),
  );
  testWidgets('supervivencia', (t) => shot(t, '14_supervivencia', HomeTab.survival, feed: smart, height: 1050));
  testWidgets('supervivencia, oscuro', (t) => shot(t, '14b_supervivencia_oscuro', HomeTab.survival, feed: smart, dark: true));
  testWidgets(
    'prepararte',
    (t) => shot(t, '14c_prepararte', HomeTab.survival, feed: busy, height: 1700, before: (t) => row(t, 'Qué preparar esta semana')),
  );
  testWidgets(
    'brújula y camino de vuelta',
    (t) => shot(
      t,
      '14d_brujula',
      HomeTab.survival,
      height: 1700,
      before: (t) async {
        await row(t, 'Brújula y camino de vuelta');
        await row(t, 'Volver por donde vine');
      },
    ),
  );
  // La central: al día, y caída (el móvil sigue solo).
  void central(ModuleHost h, {Duration old = const Duration(minutes: 9), String? problem}) => h.bus.publish(
    CentralState(source: 'central', at: _now, made: _now.subtract(old), checkedAt: _now, sourcesOk: 458, sourcesTotal: 479, headlines: 4917, byAi: true, problem: problem),
  );
  void smartCentral(ModuleHost h) {
    smart(h);
    central(h);
  }

  void news(ModuleHost h) {
    smartCentral(h);
    h.bus.publish(NowDemo.board(_now, situation: h.blackboard.latest<SituationBoard>()?.situations.firstOrNull?.id));
  }

  testWidgets('hoy con la central al día', (t) => shot(t, '10g_hoy_central', HomeTab.today, feed: news, height: 1500));
  testWidgets('hoy con noticias, oscuro', (t) => shot(t, '10h_hoy_oscuro', HomeTab.today, feed: news, dark: true, width: 360, height: 800));
  testWidgets(
    'una noticia',
    (t) => shot(
      t, '10i_noticia', HomeTab.today, //
      feed: news,
      height: 3200,
      before: (t) => tapText(t, 'Finlandia retiene un petrolero tras cortarse un segundo cable en el Báltico'),
    ),
  );
  testWidgets('la central', (t) => shot(t, '15i_central', HomeTab.more, feed: smartCentral, before: (t) => row(t, 'Central')));
  testWidgets(
    'la central, caída',
    (t) => shot(
      t, '15j_central_caida', HomeTab.more, //
      feed: (h) {
        smart(h);
        central(h, old: const Duration(hours: 3), problem: 'La central tarda en contestar.');
      },
      dark: true,
      before: (t) => row(t, 'Central'),
    ),
  );
  testWidgets('más', (t) => shot(t, '15_mas', HomeTab.more, feed: smart));
  testWidgets(
    'aciertos',
    (t) => shot(t, '15b_aciertos', HomeTab.more, feed: busy, height: 1700, before: (t) => row(t, '¿Acierta Centinela?')),
  );
  testWidgets('ajustes', (t) => shot(t, '15c_ajustes', HomeTab.more, feed: smart, height: 2000, before: (t) => row(t, 'Ajustes')));

  // Centro de inteligencia: mensajes reales de canales OSINT del 22-12-2026.
  void intel(ModuleHost h) => h.bus.publish(intelFeed(_now));
  testWidgets(
    'canales',
    (t) => shot(t, '00_canales', HomeTab.more, feed: intel, before: (t) => row(t, 'Canales en directo')),
  );
  testWidgets(
    'canales: un sitio',
    (t) => shot(
      t,
      '00b_canales_sitio',
      HomeTab.more,
      feed: intel,
      before: (t) async {
        await row(t, 'Canales en directo');
        await t.tap(find.text('Kremenchuk').first);
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets(
    'canales: lista',
    (t) => shot(
      t,
      '00d_canales_lista',
      HomeTab.more,
      feed: intel,
      before: (t) async {
        await row(t, 'Canales en directo');
        await t.tap(find.byTooltip('Canales'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets('mundo', (t) => shot(t, '15d_mundo', HomeTab.more, before: (t) => row(t, 'Mundo')));
  testWidgets('mundo completo', (t) => shot(t, '15e_mundo_completo', HomeTab.more, height: 3600, before: (t) => row(t, 'Mundo')));
  testWidgets(
    'aquí y ahora',
    (t) => shot(t, '14e_aqui_y_ahora', HomeTab.survival, height: 1400, before: (t) => row(t, 'Aquí y ahora')),
  );
  testWidgets(
    'radar, desde la tarjeta Cerca del Panel',
    (t) => shot(
      t,
      '14f_radar',
      HomeTab.survival,
      paused: true,
      before: (t) async {
        await row(t, 'Aquí y ahora');
        await t.tap(find.text('Cerca'));
        await t.pumpAndSettle();
      },
    ),
  );
  testWidgets('grupo vacío', (t) => shot(t, '15g_grupo', HomeTab.more, messages: false, paused: true, before: (t) => row(t, 'Grupo')));
  testWidgets('grupo con mensajes', (t) => shot(t, '15h_grupo_chat', HomeTab.more, paused: true, before: (t) => row(t, 'Grupo')));
  testWidgets(
    'ajustes del grupo',
    (t) => shot(
      t,
      '15i_grupo_clave',
      HomeTab.more,
      paused: true,
      before: (t) async {
        await row(t, 'Grupo');
        await t.tap(find.byTooltip('Ajustes del grupo'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField).at(2), 'K7QF-2MXA-9TRD');
      },
    ),
  );
  testWidgets('saber', (t) async {
    // Las fotos de la lista, leídas antes (E/S real) para que la pantalla las tome de la caché.
    final photos = PlantPhotos.of(books);
    await t.runAsync(() => Future.wait(plants.plants.take(8).map((p) => photos.photo(p.photoKey))));
    await shot(
      t,
      '14g_plantas',
      HomeTab.survival,
      before: (t) async {
        await row(t, 'Plantas silvestres');
        await _settleIo(t);
      },
    );
  });
  testWidgets(
    'saber: biblioteca',
    (t) => shot(
      t,
      '14h_biblioteca',
      HomeTab.survival,
      height: 2400,
      before: (t) async {
        final f = find.textContaining('Biblioteca (');
        await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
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

  // Fase 2: guías, manuales, vídeos, huerto y conversación, con lo que va en la app.
  final catalog = ManualCatalog.parse(File('assets/saber/manuales.json').readAsStringSync());
  final guides = GuideBook.parse(File('assets/saber/guias.json').readAsStringSync(), manualRef: catalog.refOf);
  final videos = SkillVideo.parse(File('assets/saber/videos.json').readAsStringSync());
  final garden = GardenBook.parse(File('assets/saber/huerto.json').readAsStringSync());
  Manual manual(String id) => Manual.fromJson(
    jsonDecode(utf8.decode(gzip.decode(File('assets/saber/manuales/$id.json.gz').readAsBytesSync()))) as Map<String, dynamic>,
  );
  // Las plantas se leen en setUpAll: el índice, cuando haga falta.
  final ailments = AilmentBook.parse(File('assets/saber/dolencias.json').readAsStringSync());
  late final index = DocsIndex.build(guides: guides, ailments: ailments, manuals: [for (final c in catalog.cards) manual(c.id)], plants: plants, safety: safety);
  final now = DateTime(2026, 5, 20);
  final shelf = OfflineShelf(directory: () async => throw const FileSystemException('sin carpeta'));
  Widget chat(String q, {EventBus? bus}) {
    final b = bus ?? EventBus();
    return ChatScreen(
      board: Blackboard(b),
      bus: b,
      initial: q,
      sources: Future.value(
        ChatSources(index: index, guides: guides, safety: safety, remedies: remedies, plants: plants),
      ),
    );
  }

  testWidgets('fase 2: supervivencia', (t) async {
    final host = ModuleHost(modules: []);
    await page(
      t,
      '20_supervivencia',
      Scaffold(
        body: SurvivalScreen(
          host: host,
          library: BookLibrary(directory: () async => throw const FileSystemException('sin carpeta')),
          onSearch: ({section}) {},
          now: () => now,
          shelf: Future.value((
            guides: guides,
            manuals: catalog,
            videos: videos,
            garden: garden,
            ailments: ailments,
            remedies: remedies,
          )),
        ),
      ),
      height: 2800,
    );
  });
  testWidgets('fase 2: tema de fuego', (t) async {
    final topic = guides.topics.firstWhere((x) => x.id == 'fuego');
    await page(t, '20b_tema_fuego', SkillTopicScreen(topic: topic, book: guides, videos: videos), height: 1300);
  });
  testWidgets('fase 2: guía', (t) async {
    await page(t, '20c_guia', SkillGuideScreen(guide: guides['fuego_lluvia']!, book: guides, videos: Future.value(videos)), height: 1900);
  });
  testWidgets('fase 2: guía oscura', (t) async {
    final g = guides['salud_hemorragia']!;
    await page(t, '20d_guia_oscura', SkillGuideScreen(guide: g, book: guides, videos: Future.value(videos)), height: 1900, dark: true);
  });
  testWidgets('fase 2: manual', (t) async {
    await page(
      t,
      '20e_manual',
      ManualScreen(id: 'fm3-05-70', page: 58, manual: Future.value(manual('fm3-05-70')), catalog: Future.value(catalog), shelf: shelf),
      height: 1700,
    );
  });
  testWidgets('fase 2: estantería', (t) => page(t, '20f_manuales', ManualsScreen(catalog: catalog), height: 2300));
  testWidgets('fase 2: vídeos', (t) async {
    await page(t, '20g_videos', VideosScreen(videos: videos, topics: guides.topics, shelf: shelf), height: 1700);
  });
  testWidgets('fase 2: huerto', (t) async {
    await page(t, '20h_huerto', GardenScreen(garden: garden, guides: guides, now: () => now), height: 2900);
  });
  testWidgets('fase 2: cultivo', (t) async {
    await page(t, '20i_cultivo', CropScreen(crop: garden.crops.first, today: gardenHalf(now)), height: 1100);
  });
  testWidgets('fase 2: conversación', (t) => page(t, '20j_charla', chat('¿Cómo hago fuego con lluvia?'), height: 1900));
  testWidgets('fase 2: conversación sin guía', (t) => page(t, '20k_charla_manual', chat('¿cómo hago una hamaca?'), height: 1700));
  testWidgets('fase 2: planta de Bélgica', (t) async {
    final p = plants.plants.firstWhere((p) => p.shortScientific == 'Convallaria majalis');
    await page(t, '20m_planta_belgica', PlantScreen(plant: p, safety: safety, remedies: remedies), height: 1600);
  });
  testWidgets('fase 3: curar con plantas', (t) async {
    await page(t, '21_dolencias', AilmentsScreen(ailments: ailments, remedies: remedies, guides: guides), height: 3000);
  });
  testWidgets('fase 3: gripe', (t) async {
    await page(t, '21b_gripe', AilmentScreen(ailment: ailments['gripe']!, remedies: remedies, guides: guides), height: 4300);
  });
  testWidgets('fase 3: herida, oscuro', (t) async {
    await page(t, '21c_herida_oscura', AilmentScreen(ailment: ailments['herida']!, remedies: remedies, guides: guides), height: 4300, dark: true);
  });
  testWidgets('fase 3: preguntar por el dolor de cabeza', (t) => page(t, '21d_charla_cabeza', chat('me duele la cabeza'), height: 1700));
  testWidgets('fase 3: trampas', (t) async {
    final topic = guides.topics.firstWhere((x) => x.id == 'trampas');
    await page(t, '21e_trampas', SkillTopicScreen(topic: topic, book: guides, videos: videos), height: 1700);
  });
  testWidgets('fase 3: construir', (t) async {
    final topic = guides.topics.firstWhere((x) => x.id == 'construir');
    await page(t, '21f_construir', SkillTopicScreen(topic: topic, book: guides, videos: videos), height: 2300);
  });
  testWidgets('fase 3: ficha del jengibre', (t) async {
    final r = remedies['jengibre_mareo']!;
    await page(t, '21g_ficha_remedio', Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [RemedyCard(remedy: r, open: true)])), height: 2000);
  });
  // Fase 4: descargas, fotos y preguntas sobre aquí y ahora.
  Future<(EventBus, Blackboard)> bus(WidgetTester t, List<AppEvent> events) async {
    final b = EventBus();
    final board = Blackboard(b);
    events.forEach(b.publish);
    await t.pump();
    return (b, board);
  }

  testWidgets('descargas', (t) async {
    final when = DateTime(2026, 12, 29, 20);
    final (b, board) = await bus(t, [
      BrainState(source: 'brain', at: when, phase: BrainPhase.downloading, line: 'Descargando. Faltan 1,4 GB.', progress: 46, downloadBytes: 2752774144),
      LocationFix(source: 'gps', at: when, point: const GeoPoint(50.4669, 4.8675), accuracyM: 8),
    ]);
    final depot = Depot()
      ..adopt(
        DepotJob(id: 'modelo:gemma', kind: 'modelo', title: 'La inteligencia', path: 'x', bytes: 2588147712)..received = 1190000000,
      )
      ..adopt(DepotJob(id: 'saber:a', kind: 'saber', title: 'Vídeo: Poner un torniquete', path: 'y', bytes: 4 << 20)..received = 1 << 20)
      ..adopt(DepotJob(id: 'libro:w', kind: 'libro', title: 'Medicina (Wikipedia)', path: 'z', bytes: 163 << 20));
    depot.job('modelo:gemma')!
      ..state = JobState.running
      ..speed = 6200000;
    depot.job('libro:w')!
      ..state = JobState.waiting
      ..wait = WaitFor.wifi
      ..note = 'Espera al wifi para no gastar tus datos.';
    final kit = OfflineKit(
      board: board,
      bus: b,
      library: BookLibrary(directory: () async => throw const FileSystemException('sin carpeta')),
      shelf: shelf,
      packs: MapPacks(dir: () async => null),
      catalog: Future.value(CatalogBook.parse(File('assets/saber/biblioteca.json').readAsStringSync())),
      videos: Future.value(videos),
      aerial: Future.value(AerialBook.parse(File('assets/mapa/fuentes.json').readAsStringSync())),
      now: () => when,
    );
    await page(t, '22a_descargas', DownloadsScreen(board: board, bus: b, kit: kit, depot: depot, now: () => when), height: 1500);
    kit.dispose();
  });

  Future<void> photo(WidgetTester t, String name, PhotoAsk ask, Eyes eyes, {List<AppEvent> events = const [], double height = 1500}) async {
    final (b, board) = await bus(t, events);
    b.on<AiLookRequest>().listen(
      (e) => b.publish(
        AiLookAnswer(
          source: 'ai',
          at: now,
          id: e.id,
          text:
              'VEO: Un cable eléctrico caído sobre la acera mojada, junto a una farola.\nPELIGROS: cable eléctrico caído; agua alrededor\n'
              'NO SE SABE: si el cable tiene corriente.',
        ),
      ),
    );
    await page(
      t,
      name,
      PhotoScreen(
        ask: ask,
        board: board,
        bus: b,
        eyes: eyes,
        photo: File('no-hay.jpg'),
        sources: Future.value(ChatSources(index: index, guides: guides, safety: safety, remedies: remedies, plants: plants)),
        now: () => DateTime(2026, 12, 29),
      ),
      height: height,
    );
  }

  testWidgets('foto de una planta', (t) async {
    final labels = PlantLabels.parse(File('assets/saber/iris/especies.json').readAsStringSync());
    final sight = PlantEye.read(
      [
        [for (final s in labels.species) switch (s) { 'Convallaria majalis' => .63, 'Allium ursinum' => .33, _ => 0.0 }],
      ],
      labels,
      book: plants,
      safety: safety,
    );
    await photo(t, '22b_foto_planta', PhotoAsk.plant, _Eyes(sight: sight), height: 2700);
  });
  testWidgets('foto de una etiqueta', (t) async {
    await photo(
      t,
      '22c_foto_etiqueta',
      PhotoAsk.label,
      const _Eyes(text: 'Volkoren koekjes\nIngrediënten: tarwebloem, boter (melk), suiker, hazelnoten, ei\nTENMINSTE HOUDBAAR TOT:\n12/08/2026'),
    );
  });
  testWidgets('foto de lo que hay', (t) async {
    await photo(
      t,
      '22d_foto_mirar',
      PhotoAsk.look,
      const _Eyes(),
      events: [AiState(source: 'ai', at: now, supported: true, active: const {AiTask.vision: AiCatalog.visionModel})],
      height: 1400,
    );
  });
  testWidgets('preguntar qué pasa hoy', (t) async {
    final b = EventBus();
    final board = Blackboard(b);
    b.publish(LocationFix(source: 'gps', at: DateTime(2026, 12, 29, 14), point: const GeoPoint(50.4669, 4.8675), accuracyM: 8));
    await t.pump();
    await page(
      t,
      '22e_charla_luz',
      ChatScreen(
        board: board,
        bus: b,
        initial: '¿A qué hora anochece?',
        now: () => DateTime(2026, 12, 29, 14, 5),
        sources: Future.value(ChatSources(index: index, guides: guides, safety: safety)),
      ),
      height: 800,
    );
  });

  testWidgets('fase 2: no está escrito', (t) => page(t, '20l_charla_nada', chat('receta de tiramisú'), height: 900));

  testWidgets('saber: ficha del cólquico, lista negra y confusión', (t) async {
    final colquico = plants.plants.firstWhere((p) => p.scientific.startsWith('Colchicum'));
    await page(t, '7e_saber_colquico', PlantScreen(plant: colquico, safety: safety), height: 2200);
  });
  testWidgets('saber: pregunta de urgencia', (t) async {
    await page(
      t,
      '7f_pregunta_urgencia',
      chat('Se ha comido una seta del monte y vomita'),
      height: 1800,
    );
  });
  testWidgets('saber: ficha de remedio (EMA)', (t) async {
    await page(
      t,
      '7g_remedio_garganta',
      chat('Me duele la garganta y tengo tos seca'),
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
      chat('Mi hijo de 5 años tiene diarrea'),
      height: 2350,
    );
  });

  // Tema oscuro.
  testWidgets('oscuro: mundo', (t) => shot(t, '15f_mundo_oscuro', HomeTab.more, dark: true, before: (t) => row(t, 'Mundo')));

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
