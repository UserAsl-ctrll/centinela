import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/imint/client_pdf.dart';
import 'package:centinela/app/imint/client_report.dart';
import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/app/map/tile_map.dart';
import 'package:centinela/app/screens/imint_reports.dart';
import 'package:centinela/app/screens/imint_zones.dart';
import 'package:centinela/app/screens/intel_hub.dart';
import 'package:centinela/app/screens/vhr_image.dart';
import 'package:centinela/app/screens/vhr_shared.dart';
import 'package:centinela/app/screens/watch_imint.dart';
import 'package:centinela/app/ui/components.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/imint.dart';
import 'package:centinela/core/vhr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/imint_demo.dart';
import '../support/vhr_demo.dart';

final now = DateTime.utc(2026, 12, 17, 16, 5);

/// Sin red: las teselas fallan enseguida y el mapa pinta su fondo.
void noTiles() {
  final shared = TileCache.shared;
  TileCache.shared = TileCache(dir: () async => null, fetch: (_) async => throw const TileError('x', status: 404));
  addTearDown(() => TileCache.shared = shared);
}

void tall(WidgetTester tester, double height) {
  tester.view.physicalSize = Size(390 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Widget app(Widget home) => MaterialApp(theme: buildTheme(), home: home);

/// El bus, la pizarra y lo que publican las pantallas.
class Rig {
  Rig() {
    board = Blackboard(bus);
    bus.all.listen(seen.add);
  }
  final bus = EventBus();
  late final Blackboard board;
  final seen = <AppEvent>[];

  List<T> of<T extends AppEvent>() => seen.whereType<T>().where((e) => e.source == 'ui').toList();
}

/// Las fichas de ejemplo (sin escribir los archivos: no hacen falta).
final images = vhrDemoImages(Directory('/nada'), write: false);
VhrImage image(String id) => images.firstWhere((i) => i.id == id);

ImintBoard demoImint({ImintReport? report}) => imintDemoBoard(
  now,
  extraSites: vhrDemoUserSites,
  active: vhrDemoActive(now),
  lastReport: report,
  counts: vhrDemoCounts(now),
);

Future<Rig> rig(WidgetTester tester, {VhrBoard? hub, ImintBoard? imint, List<AppEvent> more = const []}) async {
  final r = Rig();
  addTearDown(r.board.dispose);
  if (imint != null) r.bus.publish(imint);
  if (hub != null) r.bus.publish(hub);
  for (final e in more) {
    r.bus.publish(e);
  }
  await tester.pump();
  return r;
}

Future<void> tapKey(WidgetTester tester, String key, {bool settle = false}) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void main() {
  group('visor', () {
    testWidgets('recuadros con etiqueta, recuentos por clase, ficha y crédito; se ocultan y se vuelven a ver', (tester) async {
      tall(tester, 1000);
      final r = await rig(tester, hub: vhrDemoHub(now, images, reviewed: false));
      await tester.pumpWidget(
        app(VhrImageScreen(board: r.board, bus: r.bus, now: () => now, image: image(vhrDemoNow), siteName: 'Smuravyevo')),
      );
      await tester.pump();

      expect(find.text('Smuravyevo'), findsOneWidget);
      expect(find.text('Imagen © Vantor 2026'), findsOneWidget, reason: 'el crédito, sobre la imagen');
      expect(find.text('Sin revisar'), findsOneWidget);
      expect(find.byKey(const ValueKey('vhr-box:f1')), findsOneWidget);
      expect(find.byKey(const ValueKey('vhr-box:x1')), findsOneWidget, reason: 'el descartado se ve a trazos');
      // Recuentos sin los descartados: 7 cazas, 3 aviones grandes, 2 helicópteros, 4 vehículos.
      final chips = tester.widgetList<VhrCountChip>(find.byType(VhrCountChip)).map((c) => (c.cls, c.count)).toList();
      expect(chips, [(VhrClass.fighter, 7), (VhrClass.largeAircraft, 3), (VhrClass.helicopter, 2), (VhrClass.vehicle, 4)]);
      expect(find.text('OBJETOS · 16'), findsOneWidget);
      // La ficha.
      expect(find.text('Vantor'), findsOneWidget);
      expect(find.text('WorldView Legion (óptico)'), findsOneWidget);
      expect(find.text('13\u00A0dic\u00A02026 · 08:52\u00A0UTC'), findsOneWidget);
      expect(find.text('30\u00A0cm por píxel'), findsOneWidget);
      expect(find.text('Comercial de Vantor (SkyFi), con crédito'), findsOneWidget);
      expect(find.text('Apta para informes de cliente'), findsOneWidget);

      await tapKey(tester, 'vhr-show');
      expect(find.byKey(const ValueKey('vhr-box:f1')), findsNothing);
      expect(find.text('Recuadros ocultos'), findsOneWidget);
      await tapKey(tester, 'vhr-show');
      expect(find.byKey(const ValueKey('vhr-box:f1')), findsOneWidget);
    });

    testWidgets('Wayback: marcada como uso personal', (tester) async {
      tall(tester, 1000);
      final r = await rig(tester, hub: vhrDemoHub(now, images));
      await tester.pumpWidget(app(VhrImageScreen(board: r.board, bus: r.bus, now: () => now, image: image(vhrDemoWayback))));
      await tester.pump();
      expect(find.text('Uso personal'), findsOneWidget);
      expect(find.text('Solo uso personal: no va a informes'), findsOneWidget);
      expect(find.text('Sin recuadros'), findsOneWidget);
    });

    testWidgets('revisión: cambiar de clase con nota, descartar, dibujar uno nuevo y marcar como revisado', (tester) async {
      tall(tester, 1000);
      final r = await rig(tester, hub: vhrDemoHub(now, images, reviewed: false));
      await tester.pumpWidget(
        app(VhrImageScreen(board: r.board, bus: r.bus, now: () => now, image: image(vhrDemoNow), siteName: 'Smuravyevo')),
      );
      await tester.pump();

      // Un caza propuesto: pasa a helicóptero, con nota.
      await tester.tap(find.byKey(const ValueKey('vhr-box:f1')));
      await tester.pumpAndSettle();
      expect(find.text('Revisar recuadro'), findsOneWidget);
      expect(find.textContaining('Propuesto por gemini-3.8-flash'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vhr-cls:helicopter')));
      await tester.pump();
      await tester.tap(find.text('posible señuelo'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('vhr-box-confirm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cambios sin guardar'), findsOneWidget);

      // Un camión, descartado.
      await tester.tap(find.byKey(const ValueKey('vhr-box:v1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vhr-box-reject')));
      await tester.pumpAndSettle();

      // Arrastrando se añade uno; se elige su clase.
      await tapKey(tester, 'vhr-add');
      expect(find.byKey(const ValueKey('vhr-draw')), findsOneWidget);
      final c = tester.getCenter(find.byKey(const ValueKey('vhr-draw')));
      await tester.dragFrom(c - const Offset(40, 30), const Offset(70, 50));
      await tester.pumpAndSettle();
      expect(find.text('Recuadro nuevo'), findsOneWidget);
      expect(find.byKey(const ValueKey('vhr-draw')), findsNothing, reason: 'uno cada vez');
      await tester.tap(find.byKey(const ValueKey('vhr-cls:armored')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('vhr-box-confirm')));
      await tester.pumpAndSettle();
      expect(r.of<VhrReviewed>(), isEmpty, reason: 'nada se guarda hasta marcarlo');

      await tapKey(tester, 'vhr-review');
      expect(r.of<VhrReviewed>(), hasLength(1));
      final a = r.of<VhrReviewed>().single.analysis;
      expect(a.imageId, vhrDemoNow);
      expect(a.reviewed, isTrue);
      final f1 = a.boxes.firstWhere((b) => b.id == 'f1');
      expect((f1.cls, f1.status, f1.note), (VhrClass.helicopter, VhrBoxStatus.confirmed, 'posible señuelo'));
      expect(a.boxes.firstWhere((b) => b.id == 'v1').status, VhrBoxStatus.rejected);
      expect(a.boxes.where((b) => b.status == VhrBoxStatus.proposed), isEmpty, reason: 'lo que queda cuenta como confirmado');
      final added = a.boxes.where((b) => b.by == 'analista').single;
      expect((added.cls, added.status), (VhrClass.armored, VhrBoxStatus.confirmed));
      expect(added.w, greaterThan(0.1));
      expect(a.counts[VhrClass.fighter], 6);
      expect(a.counts[VhrClass.helicopter], 3);
      expect(a.counts[VhrClass.vehicle], 3);
      expect(a.counts[VhrClass.armored], 1);
      await tester.pump(const Duration(seconds: 5)); // el aviso se va
      await tester.pumpAndSettle();

      // Proponer recuadros: pide la detección de esta imagen.
      await tapKey(tester, 'vhr-propose');
      expect(r.of<VhrDetectRequest>(), hasLength(1));
      expect(r.of<VhrDetectRequest>().single.image.id, vhrDemoNow);
      expect(find.text('Esperando…'), findsOneWidget);
      // Llega un recuadro nuevo que no pisa a ninguno: se suma y hay que volver a revisar.
      r.bus.publish(
        VhrDetectResult(
          source: 'vhr_detect',
          at: now,
          imageId: vhrDemoNow,
          analysis: VhrAnalysis(
            imageId: vhrDemoNow,
            boxes: const [VhrBox(id: 'n1', cls: VhrClass.ship, x: 0.9, y: 0.92, w: 0.04, h: 0.03, conf: 0.6, by: 'gemini')],
            at: now,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Esperando…'), findsNothing);
      expect(find.byKey(const ValueKey('vhr-box:n1')), findsOneWidget);
      expect(find.text('Marcar como revisado'), findsOneWidget);
    });

    testWidgets('comparación: mismo recuadro con deslizador y diferencia por clase; si no, lado a lado', (tester) async {
      tall(tester, 1200);
      final r = await rig(tester, hub: vhrDemoHub(now, images));
      await tester.pumpWidget(
        app(VhrImageScreen(board: r.board, bus: r.bus, now: () => now, image: image(vhrDemoNow), siteName: 'Smuravyevo')),
      );
      await tester.pump();
      await tapKey(tester, 'vhr-compare', settle: true);
      expect(find.byType(VhrCompareScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('vhr-slider')), findsOneWidget);
      expect(find.byType(BeforeAfter), findsOneWidget);
      // Antes 4 cazas y 2 grandes; ahora 7 y 3.
      expect(find.text('+3'), findsOneWidget);
      expect(find.text('+1'), findsNWidgets(2), reason: 'aviones grandes y helicópteros');
      expect(find.text('0'), findsOneWidget, reason: 'vehículos');
      expect(find.text('+5'), findsOneWidget, reason: 'total');

      // Otro recuadro: lado a lado.
      final far = VhrImage(
        id: 'lejos',
        siteId: vhrDemoSite,
        candidateId: 'c',
        provider: 'Umbra',
        capturedAt: DateTime.utc(2026, 11, 1),
        gsdM: 0.5,
        path: '/nada/lejos.png',
        width: 100,
        height: 100,
        aoi: VhrAoi.around(58.9, 28.2, 1),
        credit: 'Umbra',
        sar: true,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(VhrCompareScreen(board: r.board, before: far, after: image(vhrDemoNow))));
      await tester.pump();
      expect(find.byKey(const ValueKey('vhr-side-by-side')), findsOneWidget);
      expect(find.byType(BeforeAfter), findsNothing);
      expect(vhrSameAoi(image(vhrDemoNow).aoi, image(vhrDemoPrev).aoi), isTrue);
      expect(vhrPrevious(images, image(vhrDemoNow))?.id, vhrDemoPrev);
    });
  });

  group('ficha del sitio', () {
    testWidgets('zona activa, alta resolución con lo gratis primero, compra con diálogo y búsqueda', (tester) async {
      tall(tester, 4200);
      noTiles();
      final r = await rig(tester, imint: demoImint(), hub: vhrDemoHub(now, images));
      await tester.pumpWidget(app(ImintSiteScreen(board: r.board, bus: r.bus, now: () => now, siteId: vhrDemoSite)));
      await tester.pump();

      // Zona activa automática, con su fecha.
      expect(find.text('Zona activa'), findsOneWidget);
      expect(find.text('Automática hasta el 27\u00A0dic'), findsOneWidget);
      expect(find.text('Obra nueva importante (12 ha)'), findsOneWidget);

      // Recuento a 10 m: la cifra, la mediana y la pasada con sus recuadros.
      expect(find.byKey(const ValueKey('imint-count:largeAircraft')), findsOneWidget);
      expect(find.text('aviones grandes'), findsOneWidget);
      expect(find.text('mediana 2 (+1)'), findsOneWidget);
      expect(find.textContaining('1 reflector fijo quitado'), findsOneWidget);
      expect(find.byType(MiniBarChart), findsOneWidget);

      // Catálogo: lo gratis primero, con su insignia; lo de pago, con el precio.
      expect(find.text('CATÁLOGO · 4 (2 gratis)'), findsOneWidget);
      expect(find.text('Gratis'), findsNWidgets(2));
      expect(find.text('≈\u00A019,00 USD'), findsOneWidget);
      final umbra = tester.getTopLeft(find.byKey(const ValueKey('vhr-view:umbra-1'))).dy;
      final vantor = tester.getTopLeft(find.byKey(const ValueKey('vhr-buy:vantor-1'))).dy;
      expect(umbra, lessThan(vantor));
      expect(find.text('Umbra · 50\u00A0cm'), findsOneWidget);
      expect(find.textContaining('radar'), findsWidgets);
      // El pedido en curso.
      expect(find.text('Procesando'), findsNWidgets(2), reason: 'en la candidata y en «Pedidos»');
      expect(find.text('PEDIDOS · 1'), findsOneWidget);
      // Las imágenes del sitio; la de Wayback, de uso personal.
      expect(find.byKey(const ValueKey('vhr-image:vhr-now')), findsOneWidget);
      expect(find.text('16 objetos · revisado'), findsNothing);
      expect(find.textContaining('objetos · revisado'), findsNWidgets(2));
      expect(find.text('Uso personal'), findsOneWidget);
      expect(find.byKey(const ValueKey('vhr-wayback')), findsOneWidget);
      expect(find.textContaining('Sin clave de SkyFi'), findsNothing);

      // «Ver» en una gratuita: se pide al momento.
      await tapKey(tester, 'vhr-view:umbra-1');
      var buys = r.of<VhrBuy>();
      expect(buys, hasLength(1));
      expect((buys.single.siteId, buys.single.candidate.id), (vhrDemoSite, 'umbra-1'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // De pago: un diálogo con el precio y la licencia; nada se pide hasta «Comprar».
      await tapKey(tester, 'vhr-buy:vantor-1', settle: true);
      expect(find.text('Comprar imagen'), findsOneWidget);
      expect(find.textContaining('cobrará en tu cuenta de SkyFi'), findsOneWidget);
      expect(find.text('19,00 USD'), findsOneWidget);
      expect(find.text('Comercial de Vantor (SkyFi)'), findsOneWidget);
      expect(find.textContaining('mínimo 1 km²'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vhr-km:2')));
      await tester.pump();
      expect(find.text('76,00 USD'), findsOneWidget);
      expect(r.of<VhrBuy>(), hasLength(1));
      await tester.tap(find.byKey(const ValueKey('vhr-buy-cancel')));
      await tester.pumpAndSettle();
      expect(r.of<VhrBuy>(), hasLength(1), reason: 'cancelado: no se compra');

      await tapKey(tester, 'vhr-buy:vantor-1', settle: true);
      await tester.tap(find.byKey(const ValueKey('vhr-buy-confirm')));
      await tester.pumpAndSettle();
      buys = r.of<VhrBuy>();
      expect(buys, hasLength(2));
      expect(buys.last.candidate.id, 'vantor-1');
      expect(buys.last.aoi.areaKm2, closeTo(1, 0.01));

      // Buscar ahora.
      await tapKey(tester, 'vhr-search');
      expect(r.of<VhrCue>(), hasLength(1));
      expect((r.of<VhrCue>().single.site.id, r.of<VhrCue>().single.reason), (vhrDemoSite, 'manual'));
      expect(find.text('Buscando…'), findsOneWidget);
      r.bus.publish(VhrCatalog(source: 'vhr_hub', at: now, siteId: vhrDemoSite, candidates: const [], failed: 'SkyFi: 503'));
      await tester.pump();
      await tester.pump();
      expect(find.text('SkyFi: 503'), findsOneWidget);

      // Quitar la zona activa.
      await tapKey(tester, 'imint-active');
      expect(r.of<ImintActivate>(), hasLength(1));
      expect((r.of<ImintActivate>().single.siteId, r.of<ImintActivate>().single.active), (vhrDemoSite, false));
    });

    testWidgets('sin tope o sin clave, el diálogo no deja comprar y lo dice', (tester) async {
      tall(tester, 4200);
      noTiles();
      final r = await rig(tester, imint: demoImint(), hub: vhrDemoHub(now, images, cap: 0));
      await tester.pumpWidget(app(ImintSiteScreen(board: r.board, bus: r.bus, now: () => now, siteId: vhrDemoSite)));
      await tester.pump();
      await tapKey(tester, 'vhr-buy:vantor-1', settle: true);
      expect(find.textContaining('Tu tope mensual es 0 USD'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('vhr-buy-confirm'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('vhr-buy-cancel')));
      await tester.pumpAndSettle();

      r.bus.publish(vhrDemoHub(now, images, hasKey: false));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Sin clave de SkyFi solo hay fuentes gratuitas'), findsOneWidget);
      await tapKey(tester, 'vhr-buy:vantor-1', settle: true);
      expect(find.textContaining('Falta la clave de SkyFi'), findsOneWidget);
      expect(r.of<VhrBuy>(), isEmpty);
    });

    testWidgets('OTAN y sitios propios: sin alta resolución, con el aviso', (tester) async {
      tall(tester, 3000);
      noTiles();
      final r = await rig(tester, imint: demoImint(), hub: vhrDemoHub(now, images));
      await tester.pumpWidget(app(ImintSiteScreen(board: r.board, bus: r.bus, now: () => now, siteId: 'nato-rukla')));
      await tester.pump();
      expect(find.textContaining('solo en el lado ruso o bielorruso'), findsOneWidget);
      expect(find.byKey(const ValueKey('vhr-search')), findsNothing);
      expect(find.textContaining('solo a 10\u00A0m'), findsWidgets);

      await tester.pumpWidget(
        app(ImintSiteScreen(board: r.board, bus: r.bus, now: () => now, siteId: vhrDemoUserSites.first.id)),
      );
      await tester.pump();
      expect(find.textContaining('los sitios propios se vigilan solo a 10'), findsOneWidget);
      expect(find.byKey(const ValueKey('vhr-search')), findsNothing);
      // También se puede fijar como zona activa.
      await tapKey(tester, 'imint-active');
      expect(r.of<ImintActivate>().single.active, isTrue);
    });
  });

  group('zonas activas y sitios propios', () {
    testWidgets('lista, quitar una zona, quitar y añadir un sitio propio', (tester) async {
      tall(tester, 1600);
      final r = await rig(tester, imint: demoImint());
      await tester.pumpWidget(app(ImintZonesScreen(board: r.board, bus: r.bus, now: () => now)));
      await tester.pump();

      expect(find.text('ZONAS ACTIVAS · 2'), findsOneWidget);
      expect(find.text('Automática hasta el 27\u00A0dic'), findsOneWidget);
      expect(find.text('Fijada el 14\u00A0dic'), findsOneWidget);
      expect(find.text('SITIOS PROPIOS · 2 DE 30'), findsOneWidget);
      expect(find.text('Depósito al sur de Pskov'), findsOneWidget);
      expect(find.textContaining('se vigilan solo a 10'), findsOneWidget);

      await tapKey(tester, 'zone-off:ru-kamenka');
      expect((r.of<ImintActivate>().single.siteId, r.of<ImintActivate>().single.active), ('ru-kamenka', false));

      await tapKey(tester, 'user-site-remove:${vhrDemoUserSites.first.id}', settle: true);
      expect(find.text('Dejar de vigilar'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('user-site-remove-ok')));
      await tester.pumpAndSettle();
      expect(r.of<ImintUserSite>().single.remove, isTrue);
      expect(r.of<ImintUserSite>().single.site.id, vhrDemoUserSites.first.id);

      // Añadir: sin nombre no deja; con todo, publica el sitio con su radio.
      await tapKey(tester, 'user-site-add', settle: true);
      expect(find.text('Vigilar un sitio propio'), findsOneWidget);
      await tapKey(tester, 'user-site-save');
      expect(find.text('Ponle un nombre.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('user-site-name')), 'Depósito de Ostrov');
      await tester.enterText(find.byKey(const ValueKey('user-site-coords')), '57,35, 28,36');
      await tapKey(tester, 'user-zone:leningrad');
      await tapKey(tester, 'user-side:russia');
      await tapKey(tester, 'user-kind:storageDepot');
      await tapKey(tester, 'user-site-save', settle: true);
      final added = r.of<ImintUserSite>().last;
      expect(added.remove, isFalse);
      expect(added.site.id, startsWith('user-deposito-de-ostrov-'));
      expect(
        (added.site.name, added.site.zone, added.site.side, added.site.kind),
        ('Depósito de Ostrov', ImintZone.leningrad, ImintSide.russia, SiteKind.storageDepot),
      );
      expect((added.site.lat, added.site.lon, added.site.halfKm), (57.35, 28.36, 2.0));
    });

    testWidgets('el mapa del vigía: pulsación larga o «Vigilar aquí» abren la hoja con el punto y la zona', (tester) async {
      tall(tester, 3200);
      noTiles();
      final r = await rig(tester, imint: demoImint());
      await tester.pumpWidget(app(ImintScreen(board: r.board, bus: r.bus, now: () => now)));
      await tester.pump();
      expect(find.text('Zonas activas · 2'), findsOneWidget);
      expect(find.byKey(const ValueKey('imint-reports')), findsOneWidget);

      // En una esquina, lejos de las marcas (que tienen su propio aviso al mantener).
      await tester.longPressAt(tester.getTopLeft(find.byType(TileMap)) + const Offset(24, 24));
      await tester.pumpAndSettle();
      expect(find.text('Vigilar un sitio propio'), findsOneWidget);
      final coords = tester.widget<TextField>(find.byKey(const ValueKey('user-site-coords'))).controller!.text;
      expect(imintParseCoords(coords), isNotNull);
      expect(
        tester.widgetList<ChoiceChip>(
          find.descendant(of: find.byType(BottomSheet), matching: find.byWidgetPredicate((w) => w is ChoiceChip && w.selected)),
        ),
        hasLength(3),
        reason: 'zona y lado del sitio más cercano, y el tipo',
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tapKey(tester, 'imint-here', settle: true);
      expect(find.text('Vigilar un sitio propio'), findsOneWidget);
      expect(imintParseCoords('60.98, 29.05'), (60.98, 29.05));
      expect(imintParseCoords('60,98 29,05'), (60.98, 29.05));
      expect(imintParseCoords('100, 29'), isNull);
    });
  });

  group('informes', () {
    testWidgets('lista: historial y último, «Analizar ahora» y la vista con todas sus partes', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tall(tester, 12000);
      final last = vhrDemoReport(now);
      final old = vhrDemoReport(now, id: 'imint-20261215', ago: const Duration(hours: 51));
      final r = await rig(
        tester,
        imint: demoImint(report: last),
        hub: vhrDemoHub(now, images),
        more: [ImintReportReady(source: 'watch', at: now, report: old)],
      );
      await tester.pumpWidget(app(ImintReportsScreen(board: r.board, bus: r.bus, now: () => now)));
      await tester.pump();
      expect(find.text('INFORMES · 2'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('imint-report:imint-20261217'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('imint-report:imint-20261215'))).dy),
      );

      await tapKey(tester, 'imint-report-now');
      expect(r.of<ImintReportNow>(), hasLength(1));
      expect(find.text('Analizando…'), findsOneWidget);
      r.bus.publish(ImintReportReady(source: 'watch', at: now, report: vhrDemoReport(now, id: 'nuevo', ago: Duration.zero)));
      await tester.pump();
      await tester.pump();
      expect(find.text('Analizando…'), findsNothing);
      expect(find.text('INFORMES · 3'), findsOneWidget);

      await tapKey(tester, 'imint-report:imint-20261217', settle: true);
      expect(find.byType(ImintReportScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('imint-bluf')), findsOneWidget);
      expect(find.textContaining('Smuravyevo reúne más aviación'), findsOneWidget);
      expect(find.text('LENINGRADO Y PSKOV'), findsOneWidget);
      expect(find.text('FRONTERA RUSIA–UCRANIA'), findsOneWidget);
      expect(find.text('ESTADO DEL VIGÍA'), findsOneWidget);
      expect(find.text('OTRAS EXPLICACIONES POSIBLES'), findsOneWidget);
      expect(find.text('Otras explicaciones posibles'), findsNothing, reason: 'va aparte, no como sección');
      expect(find.text('Smuravyevo: cazas'), findsOneWidget);
      expect(find.text('Smuravyevo: cazas (diferencia)'), findsOneWidget);
      expect(find.text('Kamenka (Víborg): más vehículos o material · superficie'), findsOneWidget);
      expect(find.text('18\u00A0ha'), findsOneWidget);
      expect(find.text('Leningrado y Pskov: cambios importantes'), findsOneWidget);
      expect(find.text('Confianza media'), findsWidgets);
      expect(find.textContaining('Redactado por Gemma 4 E2B'), findsOneWidget);
      expect(find.text('LIMITACIONES'), findsOneWidget);
      expect(find.textContaining('Imagen © Vantor 2026'), findsWidgets);
      // Las imágenes del informe y si van al PDF (la del 13 dic tiene más de 72 h).
      expect(find.byKey(const ValueKey('imint-report-image:vhr-now')), findsOneWidget);
      expect(find.text('Entra en el PDF'), findsNWidgets(2));
      expect(find.text('Exportar PDF para el cliente'), findsOneWidget);
    });

    testWidgets('el botón de exportar dice qué falta y no exporta', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tall(tester, 12000);
      final r = await rig(tester, imint: demoImint(), hub: vhrDemoHub(now, images, prevReviewed: false));
      await tester.pumpWidget(app(ImintReportScreen(board: r.board, bus: r.bus, now: () => now, report: vhrDemoReport(now))));
      await tester.pump();
      await tester.pump();
      final button = find.byKey(const ValueKey('imint-export'));
      await tester.ensureVisible(button);
      expect(find.text('Falta revisar 1 imagen'), findsOneWidget);
      expect(find.textContaining('el PDF solo lleva análisis revisados'), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);
    });

    testWidgets('tarjeta del centro de inteligencia: BLUF del último y zonas activas', (tester) async {
      tall(tester, 1600);
      noTiles();
      final r = await rig(tester, imint: demoImint(report: vhrDemoReport(now)));
      await tester.pumpWidget(app(IntelHubScreen(board: r.board, bus: r.bus, now: () => now)));
      await tester.pump();
      expect(find.text('INFORMES IMINT'), findsOneWidget);
      expect(find.textContaining('Smuravyevo reúne más aviación'), findsOneWidget);
      expect(find.text('Zonas activas: Kamenka (Víborg), Smuravyevo.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('imint-reports-card')));
      await tester.pumpAndSettle();
      expect(find.byType(ImintReportsScreen), findsOneWidget);
    });
  });

  group('modo cliente', () {
    final hub = vhrDemoHub(now, images);

    test('entran las imágenes revisadas y con más del retraso mínimo', () {
      final plan = ImintClientPlan.of(vhrDemoReport(now), hub, const ImintClientRules(), now);
      expect(plan.ok, isTrue);
      expect([for (final i in plan.images) i.image.id], [vhrDemoNow, vhrDemoPrev]);
      expect(plan.button, 'Exportar PDF para el cliente');
      expect(plan.credits, contains('Imagen © Vantor 2026'));
      expect(plan.notes, isEmpty);
    });

    test('retraso mínimo: las más nuevas no entran y se avisa', () {
      // A 5 días, la del 13 dic (hace 4 días y 7 h) no entra; la del 22 nov, sí.
      final plan = ImintClientPlan.of(vhrDemoReport(now), hub, const ImintClientRules(delayHours: 120), now);
      expect(plan.ok, isTrue);
      expect([for (final i in plan.images) i.image.id], [vhrDemoPrev]);
      expect([for (final i in plan.recent) i.id], [vhrDemoNow]);
      expect(plan.notes.single, '1 imagen con menos de 120\u00A0h no entra en el PDF (retraso mínimo).');
    });

    test('sin revisar: no se exporta y el botón lo dice', () {
      final plan = ImintClientPlan.of(vhrDemoReport(now), vhrDemoHub(now, images, reviewed: false), const ImintClientRules(), now);
      expect(plan.ok, isFalse);
      expect(plan.button, 'Falta revisar 1 imagen');
      expect(plan.blocked, contains('solo lleva análisis revisados'));
    });

    test('Wayback: nunca va a un cliente, ni su crédito', () {
      final report = vhrDemoReport(now, images: const [vhrDemoNow, vhrDemoWayback]);
      final withWb = ImintReport(
        id: report.id,
        at: report.at,
        from: report.from,
        to: report.to,
        bluf: report.bluf,
        sections: report.sections,
        confidence: report.confidence,
        by: report.by,
        imageIds: report.imageIds,
        credits: [...report.credits, 'Source: Esri, Vantor, Earthstar Geographics, and the GIS User Community'],
        limitations: report.limitations,
        facts: report.facts,
      );
      final plan = ImintClientPlan.of(withWb, hub, const ImintClientRules(), now);
      expect(plan.ok, isFalse);
      expect(plan.button, 'No exportable: uso personal');
      expect([for (final i in plan.personal) i.id], [vhrDemoWayback]);
      expect(plan.credits.where((c) => c.contains('Esri')), isEmpty);
      expect(vhrNonCommercial('EOX Sentinel-2 cloudless 2025 (CC BY-NC-SA 4.0)'), isTrue);
      expect(vhrNonCommercial('CC BY 4.0'), isFalse);
    });

    test('el retraso se guarda', () async {
      SharedPreferences.setMockInitialValues({});
      expect((await ImintClientRules.load()).delayHours, 72);
      await const ImintClientRules(delayHours: 48).save();
      expect((await ImintClientRules.load()).delayHours, 48);
    });

    test('los recuadros se pintan blancos y finos sobre la imagen', () {
      final src = img.Image(width: 200, height: 100);
      img.fill(src, color: img.ColorRgb8(120, 120, 120));
      final out = img.decodeJpg(
        vhrPaintBoxes(
          img.encodePng(src),
          const [
            VhrBox(id: 'a', cls: VhrClass.fighter, x: 0.25, y: 0.3, w: 0.25, h: 0.4),
            VhrBox(id: 'b', cls: VhrClass.fighter, x: 0.6, y: 0.3, w: 0.2, h: 0.4, status: VhrBoxStatus.rejected),
          ],
          quality: 100,
        ),
      )!;
      expect((out.width, out.height), (200, 100));
      expect(out.getPixel(50, 50).r, greaterThan(200), reason: 'borde izquierdo del recuadro');
      expect(out.getPixel(75, 50).r, lessThan(150), reason: 'dentro, la imagen');
      expect(out.getPixel(120, 50).r, lessThan(150), reason: 'el descartado no se pinta');
    });

    test('el PDF del cliente: portada, BLUF, imágenes con recuadros y pie', () async {
      final dir = Directory.systemTemp.createTempSync('vhr-pdf');
      addTearDown(() => dir.deleteSync(recursive: true));
      final files = vhrDemoImages(dir, size: 160);
      final fonts = await ImintPdfFonts.load((p) async => ByteData.sublistView(File(p).readAsBytesSync()));
      final report = vhrDemoReport(now);
      final plan = ImintClientPlan.of(report, vhrDemoHub(now, files), const ImintClientRules(), now);
      final pdf = await ImintClientPdf.build(
        report: report,
        plan: plan,
        fonts: fonts,
        now: now,
        sites: demoImint().sites,
        isolate: false,
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      expect(pdf.length, greaterThan(10000));
      expect(ImintClientPdf.fileName(report), 'centinela-imint-20261217.pdf');
      expect(ImintClientPdf.footer(plan.rules), 'No es inteligencia táctica. Retraso mínimo de 72\u00A0h.');

      // Con algo sin revisar no se construye.
      final blocked = ImintClientPlan.of(report, vhrDemoHub(now, files, reviewed: false), const ImintClientRules(), now);
      await expectLater(
        ImintClientPdf.build(report: report, plan: blocked, fonts: fonts, now: now, isolate: false),
        throwsA(isA<StateError>()),
      );
    });

    test('los hechos, en palabras', () {
      final rows = ImintFacts.rows(vhrDemoReport(now), demoImint().sites);
      expect(rows.first, ('Cambios importantes', '2'));
      expect(rows, contains(('Horas del periodo', '48')));
      expect(rows, contains(('Smuravyevo: aviones grandes (diferencia)', '+1')));
      expect(rows, contains(('Kamenka (Víborg): más vehículos o material · confianza', '82\u00A0%')));
      expect(rows, contains(('Frontera Rusia–Ucrania: cambios para vigilar', '1')));
      expect(rows, contains(('Gasto del mes en imágenes', '41,00 USD')));
      expect(rows.last, ('Datos gastados hoy', '4,2\u00A0MB'));
    });
  });
}
