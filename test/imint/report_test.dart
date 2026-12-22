import 'dart:convert';

import 'package:centinela/core/ai.dart';
import 'package:centinela/core/imint.dart';
import 'package:centinela/core/imint_report.dart';
import 'package:centinela/core/vhr.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/ai/imint_report_prompt.dart';
import 'package:centinela/modules/watch/imint/imint_part.dart';
import 'package:centinela/modules/watch/imint/report.dart';
import 'package:flutter_test/flutter_test.dart';

import 'part_test.dart' show Harness, filling, newPart, now, site;
import 'zones_test.dart' show copy, mine, minsk, nato;

/// Un sitio con datos recientes.
ImintReportSite fresh(ImintSite s) => ImintReportSite(site: s, scenes: 30, lastPass: now.subtract(const Duration(days: 1)));

SiteChange change(
  String id,
  ImintSite s, {
  ChangeKind kind = ChangeKind.vehiclesUp,
  ChangeLevel level = ChangeLevel.warning,
  double confidence = 0.8,
  double ha = 12.4,
  int daysAgo = 2,
}) => SiteChange(
  id: id,
  siteId: s.id,
  kind: kind,
  level: level,
  sensor: ImintSensor.s1,
  track: 'asc:88',
  since: now.subtract(Duration(days: daysAgo + 6)),
  at: now.subtract(Duration(days: daysAgo)),
  cells: const [13, 14, 21, 22],
  confidence: confidence,
  summary: 'Desde el 13/12 sube la señal de metal al noreste del recuadro (unas 12 ha, 3 pasadas de radar lo confirman).',
  areaHa: ha,
  measures: const {'passes': 3, 'baseline': 6},
);

VhrImage shot(String id, ImintSite s, DateTime at, {String provider = 'Vantor'}) => VhrImage(
  id: id,
  siteId: s.id,
  candidateId: 'cand-$id',
  provider: provider,
  capturedAt: at,
  gsdM: 0.3,
  path: '/datos/$id.png',
  width: 1024,
  height: 1024,
  aoi: VhrAoi.around(s.lat, s.lon, 1),
  credit: 'Imagen © $provider ${at.year}',
);

/// Recuadros de una imagen: los de [n] (confirmados si se revisó) y
/// [rejected] cazas descartados.
VhrAnalysis boxes(String imageId, Map<VhrClass, int> n, {bool reviewed = true, int rejected = 0}) => VhrAnalysis(
  imageId: imageId,
  at: now,
  reviewed: reviewed,
  boxes: [
    for (final e in n.entries)
      for (var i = 0; i < e.value; i++)
        VhrBox(
          id: '$imageId-${e.key.name}-$i',
          cls: e.key,
          x: 0.1,
          y: 0.1,
          w: 0.02,
          h: 0.02,
          status: reviewed ? VhrBoxStatus.confirmed : VhrBoxStatus.proposed,
        ),
    for (var i = 0; i < rejected; i++)
      VhrBox(id: '$imageId-no-$i', cls: VhrClass.fighter, x: 0.5, y: 0.5, w: 0.02, h: 0.02, status: VhrBoxStatus.rejected),
  ],
);

/// En la base rusa de prueba: una revisada hace 10 días (3 cazas y un
/// descartado), otra hace 2 (5 cazas y un helicóptero) y una sin revisar de
/// ayer (9 cazas propuestos). Las de la OTAN y la de un sitio propio no
/// cuentan nunca.
VhrBoard board({ImintSite? user}) {
  final items = <(VhrImage, VhrAnalysis?)>[
    (shot('a1', site, now.subtract(const Duration(days: 10))), boxes('a1', {VhrClass.fighter: 3}, rejected: 1)),
    (
      shot('a2', site, now.subtract(const Duration(days: 2))),
      boxes('a2', {VhrClass.fighter: 5, VhrClass.helicopter: 1}),
    ),
    (shot('a3', site, now.subtract(const Duration(days: 1)), provider: 'Satellogic'), boxes('a3', {VhrClass.fighter: 9}, reviewed: false)),
    (shot('n1', nato, now.subtract(const Duration(days: 2))), boxes('n1', {VhrClass.vehicle: 4})),
    if (user != null) (shot('u1', user, now.subtract(const Duration(days: 2))), boxes('u1', {VhrClass.vehicle: 7})),
  ];
  return VhrBoard(
    source: 'vhr',
    at: now,
    images: [for (final (im, _) in items) im],
    analyses: {for (final (im, a) in items) im.id: ?a},
    spentMonthUsd: 57.5,
    capMonthUsd: 100,
  );
}

Map<String, Object?> decode(String s) => jsonDecode(s) as Map<String, Object?>;

/// Un catálogo grande: [n] sitios repartidos por las zonas.
List<ImintSite> many(int n) => [
  for (var i = 0; i < n; i++)
    ImintSite(
      id: 'ru-sitio-$i',
      name: 'Base de prueba número $i',
      zone: ImintZone.values[i % ImintZone.values.length],
      side: i % ImintZone.values.length >= ImintZone.natoNorth.index ? ImintSide.nato : ImintSide.russia,
      kind: SiteKind.base,
      lat: 55 + i * 0.05,
      lon: 30,
    ),
];

/// Un periodo con [changes] cambios, [active] zonas activas, [vhr] sitios
/// con alta resolución y [blind] sitios sin datos, sobre 82 sitios.
ImintReportDraft busy({required int changes, required int active, required int vhr, required int blind}) {
  final all = many(82);
  final russian = [for (final s in all) if (s.side == ImintSide.russia) s];
  final images = <VhrImage>[];
  final analyses = <String, VhrAnalysis>{};
  for (var i = 0; i < vhr; i++) {
    final s = russian[i];
    final a = shot('v$i-a', s, now.subtract(const Duration(days: 9)));
    final b = shot('v$i-b', s, now.subtract(const Duration(days: 2)));
    final c = shot('v$i-c', s, now.subtract(const Duration(days: 1)), provider: 'Satellogic');
    images.addAll([a, b, c]);
    analyses[a.id] = boxes(a.id, {VhrClass.fighter: 4, VhrClass.largeAircraft: 2});
    analyses[b.id] = boxes(b.id, {VhrClass.fighter: 6, VhrClass.largeAircraft: 1});
    analyses[c.id] = boxes(c.id, {VhrClass.fighter: 8}, reviewed: false);
  }
  return ImintReportDraft.compose(
    id: '20261221-1200',
    at: now,
    sites: [
      for (var i = 0; i < all.length; i++) i < all.length - blind ? fresh(all[i]) : ImintReportSite(site: all[i]),
    ],
    changes: [
      for (var i = 0; i < changes; i++)
        change(
          'c$i',
          all[i],
          kind: ChangeKind.values[i % 4],
          level: i.isEven ? ChangeLevel.warning : ChangeLevel.watch,
          confidence: 0.55 + (i % 4) * 0.1,
        ),
    ],
    seen: {for (var i = 0; i < changes; i++) 'c$i': now.subtract(Duration(days: i % 3))},
    active: [
      for (var i = 0; i < active; i++)
        ImintActiveZone(
          siteId: all[i].id,
          since: now.subtract(const Duration(days: 1)),
          until: now.add(const Duration(days: 13)),
          auto: true,
          reason: 'Cambio importante: más vehículos o material desde el 13/12/2026',
        ),
    ],
    vhr: VhrBoard(source: 'vhr', at: now, images: images, analyses: analyses, spentMonthUsd: 120, capMonthUsd: 300),
    usedToday: 12 * 1024 * 1024,
    budgetToday: 25 * 1024 * 1024,
  );
}

/// Una vuelta con un cambio importante en la base de prueba (que la activa).
Future<Harness> withChange() async {
  final h = Harness(newPart());
  await h.part.load(h.store);
  h.part.putMeasures(h.store, site, filling(site.id, now.subtract(const Duration(days: 1))));
  await h.analyze();
  return h;
}

List<String> healthOf(ImintReport r) => r.sections.singleWhere((s) => s.title == ImintReportDraft.healthTitle).bullets;

void main() {
  group('informe cada 48 h', () {
    test('a las 48 h pide el texto con los hechos; lo valida, lo guarda, lo publica y avisa (P2)', () async {
      final h = await withChange();
      final change = h.last<ImintBoard>().changes.single;
      expect(h.all<ImintReportTextRequest>(), isEmpty);
      expect(h.last<ImintBoard>().lastReport, isNull);

      h.clock = now.add(ImintPart.reportEvery - const Duration(minutes: 1));
      await h.analyze();
      expect(h.all<ImintReportTextRequest>(), isEmpty, reason: 'todavía no toca');

      h.clock = now.add(ImintPart.reportEvery);
      await h.analyze();
      final req = h.all<ImintReportTextRequest>().single;
      expect(req.source, 'watch');
      expect(req.id, '20261223-1200');

      // Lo que lee la IA: hechos generales y de zona; los del sitio, en su entrada.
      final j = decode(req.factsJson);
      expect(j['informe'], req.id);
      final hechos = j['hechos'] as Map<String, Object?>;
      expect(hechos['periodo.horas'], 48);
      expect(hechos['sitios.vigilados'], 1);
      expect(hechos['sitios.sin_datos'], 0);
      expect(hechos['cambios.importantes'], 1);
      expect(hechos['cambios.nuevos'], 1);
      expect(hechos['zonas.activas'], 1);
      expect(hechos['zona.leningrad.importantes'], 1);
      expect(hechos.keys.where((k) => k.startsWith(ImintReportDraft.sitePrefix)), isEmpty);
      final zone = (j['zonas'] as List<Object?>).single as Map<String, Object?>;
      expect(zone['zona'], 'Leningrado y Pskov');
      expect(zone['clave'], 'leningrad');
      final cambio = (zone['cambios'] as List<Object?>).single as Map<String, Object?>;
      expect(cambio['id'], site.id);
      expect(cambio['sitio'], 'Base de prueba');
      expect(cambio['lado'], 'Rusia');
      expect(cambio['tipo'], 'Más vehículos o material');
      expect(cambio['nuevo'], isTrue);
      expect(cambio['sensor'], 'radar');
      expect(cambio['donde'], 'al noreste');
      final activa = (zone['activas'] as List<Object?>).single as Map<String, Object?>;
      expect(activa['automatica'], isTrue);
      expect(activa['hasta'], '4/1/2027');
      expect(activa.containsKey('motivo'), isFalse, reason: 'el motivo es el cambio, que ya va');
      final small = ImintReportPrompt.facts(req.factsJson)!;
      expect(small.trimmed, isFalse, reason: 'cabe en el modelo del móvil');

      // La IA contesta: se quita lo que no se sostiene.
      final text = jsonEncode({
        'bluf': 'En Base de prueba sube la señal del metal al noreste del recuadro. Rusia prepara una ofensiva desde allí.',
        'secciones': [
          {
            'titulo': 'Leningrado y Pskov',
            'texto': 'Sube la señal del metal en Base de prueba. Se ven 37 tanques en la explanada.',
            'sitios': [site.id],
            'puntos': ['Lo medido es una señal de radar, no un recuento.', 'Unas 999 ha de explanada.'],
          },
          {'titulo': 'Estado del vigía', 'texto': 'Todo bien.'},
        ],
        'confianza': 'alta',
        'alternativas': [
          'Maniobras de invierno.',
          'Señuelos: material falso o fuera de servicio que se deja a la vista para engañar.',
        ],
        'limitaciones': ['Una sola pasada nueva de radar.'],
      });
      await h.publish(ImintReportTextResult(source: 'ai', at: h.clock, id: req.id, text: text, by: 'gemma · prompt r1'));
      final r = h.last<ImintReportReady>().report;
      expect(r.id, req.id);
      expect(r.by, 'gemma · prompt r1');
      expect(r.from, now);
      expect(r.to, now.add(ImintPart.reportEvery));
      expect(r.bluf, 'En Base de prueba sube la señal del metal al noreste del recuadro.');
      expect(r.sections.map((s) => s.title), ['Leningrado y Pskov', ImintReportDraft.healthTitle, ImintReportDraft.alternativesTitle]);
      expect(r.sections.first.text, 'Sube la señal del metal en Base de prueba.');
      expect(r.sections.first.siteIds, [site.id]);
      expect(r.sections.first.bullets, ['Lo medido es una señal de radar, no un recuento.']);
      expect(healthOf(r), contains(startsWith('La validación quitó 3 frases del texto de la IA')));
      final alternatives = r.sections.last.bullets;
      expect(alternatives, contains('Maniobras de invierno.'));
      expect(alternatives, contains(ImintReports.alternativeFor(ChangeKind.vehiclesUp)));
      expect(alternatives.where((b) => b.startsWith('Señuelos')), hasLength(1), reason: 'sin repetir la fija');
      expect(r.limitations, [...ImintReports.limitations, 'Una sola pasada nueva de radar.']);
      expect(r.confidence, ImintReports.cap(r.facts), reason: 'la IA dijo «alta»: como mucho lo que dan los hechos');
      expect(r.changeIds, [change.id]);
      expect(r.imageIds, isEmpty);
      expect(r.credits, [ImintReports.sentinelCredit(2026)]);
      expect(r.facts['cambios.importantes'], 1);
      expect(r.facts['sitio.base_prueba.material_sube.ha'], double.parse(change.areaHa.toStringAsFixed(1)));
      expect(r.facts['sitio.base_prueba.material_sube.confianza'], (change.confidence * 100).round());
      expect(r.facts.keys, containsAll(['sitio.base_prueba.material_sube.dias', 'sitio.base_prueba.material_sube.pasadas']));

      // Tablero y guardado.
      expect(h.last<ImintBoard>().lastReport!.id, r.id);
      expect(h.part.reports.single.id, r.id);

      // El aviso sale en la vuelta siguiente, una sola vez.
      bool isReport(IntelAlert a) => a.key.startsWith('imint:informe:');
      expect(h.alerts.where(isReport), isEmpty);
      h.clock = h.clock.add(const Duration(minutes: 1));
      await h.analyze();
      final a = h.alerts.where(isReport).single;
      expect(a.key, 'imint:informe:${r.id}');
      expect(a.key, ImintPart.reportAlertKey(r.id));
      expect(a.priority, IntelPriority.p2);
      expect(a.level, ChangeLevel.info.index);
      expect(a.dimension, Dimension.imagery);
      expect(a.title, 'Informe IMINT listo');
      expect(a.what, r.bluf);
      expect(a.why, contains('Escrito por gemma · prompt r1 y validado contra lo medido.'));
      expect(a.basis, [r.id]);
      await h.analyze();
      expect(h.alerts.where(isReport), hasLength(1));

      // El siguiente, 48 h después del anterior.
      h.clock = now.add(ImintPart.reportEvery * 2 - const Duration(minutes: 1));
      await h.analyze();
      expect(h.all<ImintReportTextRequest>(), hasLength(1));
      h.clock = now.add(ImintPart.reportEvery * 2);
      await h.analyze();
      expect(h.all<ImintReportTextRequest>(), hasLength(2));
    });

    test('si la IA no contesta en 10 minutos, por reglas y con el aviso en esa vuelta', () async {
      final h = await withChange();
      h.clock = now.add(ImintPart.reportEvery);
      await h.analyze();
      final req = h.all<ImintReportTextRequest>().single;
      h.clock = h.clock.add(ImintPart.reportWait - const Duration(seconds: 1));
      await h.analyze();
      expect(h.all<ImintReportReady>(), isEmpty);

      h.clock = now.add(ImintPart.reportEvery + ImintPart.reportWait);
      await h.analyze();
      final r = h.last<ImintReportReady>().report;
      expect(r.id, req.id);
      expect(r.by, ImintReports.rulesBy);
      expect(r.bluf, startsWith('En las últimas 48 h el vigía a 10 m tiene 1 cambio importante en Leningrado y Pskov.'));
      expect(r.bluf, contains(' Lo más destacado: más vehículos o material en Base de prueba, unas '));
      expect(r.bluf, contains(' 1 es nuevo en este periodo.'));
      expect(r.bluf, contains(' En seguimiento activo: 1 sitio.'));
      expect(r.confidence, ImintReports.cap(r.facts));
      expect(r.sections.map((s) => s.title), ['Leningrado y Pskov', ImintReportDraft.healthTitle, ImintReportDraft.alternativesTitle]);
      final zone = r.sections.first;
      expect(zone.text, '1 cambio importante y 1 sitio en seguimiento activo.');
      expect(zone.siteIds, [site.id]);
      expect(zone.bullets.first, startsWith('Base de prueba: más vehículos o material al noreste del recuadro desde el '));
      expect(zone.bullets.last, startsWith('Base de prueba: en seguimiento activo hasta el 4/1/2027 (Cambio importante: '));
      expect(r.sections[1].text, startsWith('1 sitio vigilado a 10 m; todos con datos recientes. Datos usados hoy: '));
      expect(healthOf(r), ['Texto escrito por reglas: la IA del móvil no respondió en 10 minutos.']);
      expect(r.sections.last.bullets, [ImintReports.alternativeFor(ChangeKind.vehiclesUp), ...ImintReports.alternatives]);
      expect(r.limitations, ImintReports.limitations);
      expect(h.alerts.where((a) => a.key == ImintPart.reportAlertKey(r.id)), hasLength(1));

      // Una respuesta tardía no cambia nada.
      await h.publish(ImintReportTextResult(source: 'ai', at: h.clock, id: req.id, text: '{"bluf": "Tarde."}'));
      expect(h.all<ImintReportReady>(), hasLength(1));
      expect(h.part.reports.single.by, ImintReports.rulesBy);
    });

    test('si la IA falla, no devuelve el JSON o el móvil no puede con ella: reglas al momento', () async {
      final h = Harness(newPart());
      await h.part.load(h.store);
      await h.publish(ImintReportNow(source: 'pantalla', at: now));
      final req = h.last<ImintReportTextRequest>();
      expect(req.id, '20261221-1200');
      await h.publish(
        ImintReportTextResult(source: 'ai', at: now, id: req.id, by: 'gemma · prompt r1', failed: 'Sin modelo de inteligencia.'),
      );
      var r = h.last<ImintReportReady>().report;
      expect(r.id, req.id);
      expect(r.by, ImintReports.rulesBy);
      expect(r.bluf, 'En las últimas 48 h el vigía no tiene datos recientes del único sitio vigilado: todavía no se puede decir nada.');
      expect(r.confidence, ImintConfidence.low);
      expect(r.sections.map((s) => s.title), [ImintReportDraft.healthTitle, ImintReportDraft.alternativesTitle]);
      expect(r.sections.first.text, startsWith('1 sitio vigilado a 10 m; 1 sin datos recientes.'));
      expect(healthOf(r), ['Sin datos recientes: Base de prueba.', 'Texto escrito por reglas: sin modelo de inteligencia.']);

      // Texto que no es el JSON pedido.
      await h.publish(ImintReportNow(source: 'pantalla', at: now));
      final again = h.last<ImintReportTextRequest>();
      expect(again.id, '20261221-1200-2', reason: 'mismo minuto: otro id');
      await h.publish(ImintReportTextResult(source: 'ai', at: now, id: again.id, text: 'Lo siento, no puedo hacerlo.'));
      r = h.last<ImintReportReady>().report;
      expect(r.by, ImintReports.rulesBy);
      expect(healthOf(r).last, 'Texto escrito por reglas: la IA no devolvió el JSON pedido.');

      // JSON en el que la validación no deja nada.
      await h.publish(ImintReportNow(source: 'pantalla', at: now));
      final third = h.last<ImintReportTextRequest>();
      await h.publish(
        ImintReportTextResult(source: 'ai', at: now, id: third.id, text: '{"bluf": "Hay 40 tanques. Rusia prepara una invasión."}'),
      );
      r = h.last<ImintReportReady>().report;
      expect(r.by, ImintReports.rulesBy);
      expect(healthOf(r).last, 'Texto escrito por reglas: la validación no dejó nada del texto de la IA.');
      expect(h.part.reports, hasLength(3));

      // El móvil no puede con la IA: ni se le pide.
      final weak = Harness(newPart());
      await weak.part.load(weak.store);
      await weak.publish(AiState(source: 'ai', at: now, supported: false, reason: 'Sin memoria suficiente'));
      await weak.publish(ImintReportNow(source: 'pantalla', at: now));
      expect(weak.all<ImintReportTextRequest>(), isEmpty);
      final w = weak.last<ImintReportReady>().report;
      expect(w.by, ImintReports.rulesBy);
      expect(healthOf(w).last, 'Texto escrito por reglas: este móvil no puede ejecutar la IA local.');
    });

    test('a demanda: uno a la vez, del periodo que acaba ahora y sin mover el calendario', () async {
      final h = Harness(newPart());
      await h.part.load(h.store);
      await h.analyze(); // ancla del calendario
      h.clock = now.add(const Duration(hours: 5));
      await h.publish(ImintReportNow(source: 'pantalla', at: h.clock));
      await h.publish(ImintReportNow(source: 'pantalla', at: h.clock));
      final req = h.all<ImintReportTextRequest>().single;
      expect(req.id, '20261221-1700');

      await h.publish(
        ImintReportTextResult(
          source: 'ai',
          at: h.clock,
          id: req.id,
          text: '{"bluf": "Sin novedades en el periodo.", "secciones": [], "confianza": "media"}',
          by: 'gemma · prompt r1',
        ),
      );
      final r = h.last<ImintReportReady>().report;
      expect(r.bluf, 'Sin novedades en el periodo.');
      expect(r.by, 'gemma · prompt r1');
      expect(r.from, h.clock.subtract(ImintPart.reportEvery));
      expect(r.to, h.clock);
      expect(r.confidence, ImintConfidence.low, reason: 'sin datos de ningún sitio');
      expect(healthOf(r), isNot(contains(startsWith('La validación quitó'))), reason: 'solo se rebajó la confianza');

      // Otro a demanda ya se puede.
      await h.publish(ImintReportNow(source: 'pantalla', at: h.clock));
      expect(h.all<ImintReportTextRequest>(), hasLength(2));
      await h.publish(
        ImintReportTextResult(source: 'ai', at: h.clock, id: h.last<ImintReportTextRequest>().id, failed: 'Modo ahorro.'),
      );

      // El automático sigue a las 48 h del arranque.
      h.clock = now.add(ImintPart.reportEvery - const Duration(minutes: 1));
      await h.analyze();
      expect(h.all<ImintReportTextRequest>(), hasLength(2));
      h.clock = now.add(ImintPart.reportEvery);
      await h.analyze();
      expect(h.all<ImintReportTextRequest>(), hasLength(3));
    });

    test('persistencia: los 20 últimos, el pendiente tras reiniciar y el aviso por dar', () async {
      final h = Harness(newPart());
      await h.part.load(h.store);
      for (var i = 0; i < ImintPart.keepReports + 2; i++) {
        h.clock = now.add(Duration(minutes: i));
        await h.publish(ImintReportNow(source: 'pantalla', at: h.clock));
        final req = h.last<ImintReportTextRequest>();
        await h.publish(ImintReportTextResult(source: 'ai', at: h.clock, id: req.id, failed: 'Modo ahorro: la IA espera.'));
      }
      expect(h.all<ImintReportReady>(), hasLength(ImintPart.keepReports + 2));
      expect(h.part.reports, hasLength(ImintPart.keepReports));
      expect(h.part.reports.first.id, h.last<ImintReportReady>().report.id, reason: 'el más nuevo primero');
      expect(h.part.reports.last.id, '20261221-1202', reason: 'los dos primeros se borran');
      expect(h.store.part(ImintPart.reportsPart), hasLength(ImintPart.keepReports));
      expect(h.last<ImintBoard>().lastReport!.id, h.part.reports.first.id);

      // Uno pendiente al guardar: tras reiniciar se vuelve a pedir con el mismo id.
      h.clock = now.add(const Duration(hours: 1));
      await h.publish(ImintReportNow(source: 'pantalla', at: h.clock));
      final pending = h.last<ImintReportTextRequest>();
      final again = Harness(newPart(), store: copy(h.store));
      again.clock = h.clock.add(const Duration(minutes: 2));
      await again.analyze();
      expect(again.part.reports.map((r) => r.id), h.part.reports.map((r) => r.id));
      expect(again.last<ImintBoard>().lastReport!.id, h.part.reports.first.id);
      expect(again.alerts.single.key, ImintPart.reportAlertKey(h.part.reports.first.id), reason: 'el aviso que quedó por dar');
      final re = again.all<ImintReportTextRequest>().single;
      expect(re.id, pending.id);
      expect(decode(re.factsJson)['informe'], pending.id);

      await again.publish(
        ImintReportTextResult(source: 'ai', at: again.clock, id: re.id, text: '{"bluf": "Sin novedades.", "confianza": "baja"}'),
      );
      final r = again.last<ImintReportReady>().report;
      expect(r.id, pending.id);
      expect(r.bluf, 'Sin novedades.');
      expect(again.part.reports, hasLength(ImintPart.keepReports));
      expect(again.part.reports.first.id, pending.id);

      // El informe entero sobrevive a guardarse.
      final back = ImintReport.fromJson(jsonDecode(jsonEncode(r.toJson())))!;
      expect(back.id, r.id);
      expect(back.at, r.at);
      expect(back.from, r.from);
      expect(back.bluf, r.bluf);
      expect(back.by, r.by);
      expect(back.confidence, r.confidence);
      expect(back.sections.map((s) => s.title), r.sections.map((s) => s.title));
      expect(back.sections.map((s) => s.bullets), r.sections.map((s) => s.bullets));
      expect(back.limitations, r.limitations);
      expect(back.credits, r.credits);
      expect(back.facts, r.facts);
    });
  });

  group('hechos', () {
    test('claves: generales, por zona y por cambio; nuevos, sin datos y propios', () {
      final user = mine('user-granja', name: 'Granja');
      final d = ImintReportDraft.compose(
        id: 'r1',
        at: now,
        sites: [fresh(site), fresh(nato), fresh(minsk), ImintReportSite(site: user)],
        changes: [
          change('c1', site),
          change('c2', nato, kind: ChangeKind.construction, level: ChangeLevel.watch, confidence: 0.6, ha: 3.2),
          change('c3', minsk, kind: ChangeKind.clearing, level: ChangeLevel.info),
          change('c4', site, daysAgo: 20),
        ],
        seen: {'c1': now.subtract(const Duration(hours: 3)), 'c2': now.subtract(const Duration(days: 5))},
        active: [
          ImintActiveZone(siteId: site.id, since: now, until: now.add(ImintPart.activeFor), auto: true, reason: 'Cambio importante'),
        ],
        usedToday: 3 * 1024 * 1024,
        budgetToday: 25 * 1024 * 1024,
      );
      expect(d.facts, {
        'periodo.horas': 48,
        'sitios.vigilados': 4,
        'sitios.propios': 1,
        'sitios.sin_datos': 1,
        'zonas.activas': 1,
        'cambios.vigentes': 2,
        'cambios.importantes': 1,
        'cambios.vigilar': 1,
        'cambios.nuevos': 1,
        'cambios.para_saber': 1,
        'cambios.confianza_max': 80,
        'datos.hoy_mb': 3.0,
        'datos.tope_mb': 25.0,
        'zona.leningrad.importantes': 1,
        'zona.leningrad.nuevos': 1,
        'zona.leningrad.activas': 1,
        'zona.nato_north.vigilar': 1,
        'sitio.base_prueba.material_sube.ha': 12.4,
        'sitio.base_prueba.material_sube.confianza': 80,
        'sitio.base_prueba.material_sube.dias': 8,
        'sitio.base_prueba.material_sube.pasadas': 3,
        'sitio.fi_prueba.obras.ha': 3.2,
        'sitio.fi_prueba.obras.confianza': 60,
        'sitio.fi_prueba.obras.dias': 8,
        'sitio.fi_prueba.obras.pasadas': 3,
      }, reason: 'dos sitios con la misma clave corta: con el id entero');
      expect(d.changeIds, ['c1', 'c2'], reason: 'lo importante primero; ni lo de «para saber» ni lo de hace 20 días');
      expect(d.cap, ImintConfidence.high);
      expect(d.sites.map((s) => s.id), [site.id, nato.id]);
      expect(decode(d.factsJson)['hechos'], {
        for (final e in d.facts.entries)
          if (!e.key.startsWith('sitio.')) e.key: e.value,
      });

      final r = d.build();
      expect(r.by, ImintReports.rulesBy);
      expect(
        r.bluf,
        'En las últimas 48 h el vigía a 10 m tiene 1 cambio importante y 1 cambio para vigilar en 2 zonas '
        '(Leningrado y Pskov; Noruega y Finlandia). Lo más destacado: más vehículos o material en Base de prueba, '
        'unas 12 ha desde el 13/12/2026 (confianza del 80 %). 1 es nuevo en este periodo. En seguimiento activo: '
        '1 sitio. 1 sitio sin datos recientes.',
      );
      expect(r.sections.map((s) => s.title), [
        'Leningrado y Pskov',
        'Noruega y Finlandia',
        ImintReportDraft.healthTitle,
        ImintReportDraft.alternativesTitle,
      ]);
      expect(r.sections[2].text, '4 sitios vigilados a 10 m (1 propio); 1 sin datos recientes. Datos usados hoy: 3 de 25 MB.');
      expect(r.sections[2].bullets, ['Sin datos recientes: Granja.']);
      expect(r.sections.last.bullets.take(2), [
        ImintReports.alternativeFor(ChangeKind.vehiclesUp),
        ImintReports.alternativeFor(ChangeKind.construction),
      ]);
    });

    test('alta resolución: solo lo revisado, con la diferencia frente a la imagen revisada anterior', () {
      final user = mine('user-granja', name: 'Granja');
      final sites = [fresh(site), fresh(nato), fresh(user)];
      final d = ImintReportDraft.compose(id: 'r1', at: now, sites: sites, changes: const [], vhr: board(user: user));
      expect(d.facts['sitio.base_prueba.cazas'], 5);
      expect(d.facts['sitio.base_prueba.cazas_delta'], 2);
      expect(d.facts['sitio.base_prueba.helicopteros'], 1);
      expect(d.facts['sitio.base_prueba.helicopteros_delta'], 1);
      expect(d.facts['alta.revisadas'], 2);
      expect(d.facts['alta.sin_revisar'], 1);
      expect(d.facts['alta.imagenes_nuevas'], 3);
      expect(d.facts['alta.gasto_mes_usd'], 57.5);
      expect(d.facts['alta.tope_mes_usd'], 100);
      expect(d.facts.keys.where((k) => k.contains('vehiculos')), isEmpty, reason: 'ni la OTAN ni los propios');
      expect(d.imageIds, ['a2', 'a1'], reason: 'la sin revisar no se cita');
      expect(d.credits, [ImintReports.sentinelCredit(2026), 'Imagen © Vantor 2026']);
      expect(d.cap, ImintConfidence.medium);

      final zone = (decode(d.factsJson)['zonas'] as List<Object?>).single as Map<String, Object?>;
      final alta = (zone['alta_resolucion'] as List<Object?>).single as Map<String, Object?>;
      expect(alta['id'], site.id);
      expect(alta['revisado'], isTrue);
      expect(alta['recuentos'], {'cazas': 5, 'helicopteros': 1});
      expect(alta['diferencia'], {'cazas': 2, 'helicopteros': 1});
      expect(alta['pendientes'], [startsWith('Satellogic · 30 cm · ')]);
      expect(d.factsJson, isNot(contains('"cazas":9')));

      final r = d.build();
      expect(
        r.bluf,
        'En las últimas 48 h no hay cambios importantes ni para vigilar en los 3 sitios vigilados a 10 m. Alta resolución '
        'revisada: 5 cazas y 1 helicóptero en Base de prueba (+2 cazas y +1 helicóptero frente a la imagen anterior). '
        '1 imagen nueva de alta resolución espera la revisión del analista.',
      );
      final section = r.sections.first;
      expect(section.title, 'Leningrado y Pskov');
      expect(section.bullets, [
        startsWith('Base de prueba, alta resolución del 19/12/2026 (Vantor, 30 cm), revisada: 5 cazas y 1 helicóptero; '
            'frente a la del 11/12/2026: +2 cazas y +1 helicóptero.'),
        startsWith('Base de prueba: imagen nueva del 20/12/2026 (Satellogic, 30 cm) pendiente de revisión'),
      ]);
      expect(r.sections.last.bullets, contains(startsWith('Lo contado en alta resolución puede estar de paso')));

      // La IA solo puede citar los recuentos revisados.
      final t = d.validate(
        jsonEncode({
          'bluf': 'En Base de prueba hay 5 cazas, 2 más que en la imagen anterior. La imagen nueva muestra 9 cazas.',
          'secciones': [
            {'titulo': 'Alta resolución', 'texto': 'Hay 1 helicóptero. Se cuentan 12 vehículos.', 'sitios': ['base_prueba']},
          ],
          'confianza': 'alta',
        }),
      )!;
      expect(t.bluf, 'En Base de prueba hay 5 cazas, 2 más que en la imagen anterior.');
      expect(t.sections.single.text, 'Hay 1 helicóptero.');
      expect(t.sections.single.siteIds, [site.id]);
      expect(t.confidence, ImintConfidence.medium);
      expect(t.problems, contains('Recuento que no sale de una imagen revisada por el analista: «9 cazas».'));
      expect(t.problems, contains('Recuento que no sale de una imagen revisada por el analista: «12 vehículos».'));

      // Ya citada en un informe anterior: no se repite salvo en una zona activa.
      final later = ImintReportDraft.compose(
        id: 'r2',
        at: now,
        sites: sites,
        changes: const [],
        vhr: board(user: user),
        reportedImages: {'a1', 'a2'},
      );
      expect(later.facts['alta.revisadas'], 0);
      expect(later.facts['alta.sin_revisar'], 1);
      expect(later.facts.containsKey('sitio.base_prueba.cazas'), isFalse);
      expect(later.imageIds, isEmpty);
      final pinned = ImintReportDraft.compose(
        id: 'r3',
        at: now,
        sites: sites,
        changes: const [],
        vhr: board(user: user),
        reportedImages: {'a1', 'a2'},
        active: [ImintActiveZone(siteId: site.id, since: now, reason: 'La sigo yo.')],
      );
      expect(pinned.facts['sitio.base_prueba.cazas'], 5);
      expect(pinned.imageIds, ['a2', 'a1']);
    });

    test('el vigía usa la última VhrBoard y no repite lo ya citado', () async {
      final h = Harness(newPart());
      await h.part.load(h.store);
      await h.publish(board());
      await h.publish(ImintReportNow(source: 'pantalla', at: now));
      final req = h.last<ImintReportTextRequest>();
      expect((decode(req.factsJson)['hechos'] as Map<String, Object?>)['alta.revisadas'], 2);
      await h.publish(ImintReportTextResult(source: 'ai', at: now, id: req.id, failed: 'Sin modelo de inteligencia.'));
      final r = h.last<ImintReportReady>().report;
      expect(r.imageIds, ['a2', 'a1']);
      expect(r.facts['sitio.base_prueba.cazas'], 5);
      expect(r.credits, contains('Imagen © Vantor 2026'));

      h.clock = now.add(const Duration(minutes: 1));
      await h.publish(ImintReportNow(source: 'pantalla', at: h.clock));
      await h.publish(
        ImintReportTextResult(source: 'ai', at: h.clock, id: h.last<ImintReportTextRequest>().id, failed: 'Modo ahorro.'),
      );
      final next = h.last<ImintReportReady>().report;
      expect(next.id, isNot(r.id));
      expect(next.facts.containsKey('sitio.base_prueba.cazas'), isFalse);
      expect(next.facts['alta.sin_revisar'], 1);
    });

    test('caben en el modelo del móvil: sin recortar en un periodo normal y con los hechos enteros en uno lleno', () {
      final normal = busy(changes: 5, active: 3, vhr: 1, blind: 10);
      expect(normal.changeIds, hasLength(5));
      final n = ImintReportPrompt.facts(normal.factsJson)!;
      expect(n.trimmed, isFalse, reason: '${normal.factsJson.length} caracteres');

      final full = busy(changes: 16, active: 20, vhr: 8, blind: 40);
      expect(full.changeIds, hasLength(ImintReportDraft.maxChanges));
      expect(full.facts['cambios.vigentes'], 16, reason: 'los totales cuentan todos');
      expect(full.facts['zonas.activas'], 20);
      expect(full.imageIds, hasLength(ImintReportDraft.maxVhrSites * 2));
      final f = ImintReportPrompt.facts(full.factsJson)!;
      expect(f.json.length, lessThanOrEqualTo(ImintReportPrompt.maxFactsChars));
      expect(decode(f.json)['hechos'], decode(full.factsJson)['hechos'], reason: 'se recortan las listas, nunca los hechos');
    });
  });

  group('validación', () {
    const facts = <String, num>{
      'periodo.horas': 48,
      'sitios.vigilados': 10,
      'sitios.sin_datos': 3,
      'cambios.vigentes': 2,
      'cambios.confianza_max': 82,
      'sitio.base_prueba.material_sube.ha': 12.4,
    };

    test('JSON robusto: razonamiento, bloque de código, coma final y secciones como mapa', () {
      const raw =
          '<think>Primero miro {los datos}</think>\n```json\n'
          '{"bluf": "En las últimas 48 h sube la señal en 12,4 ha de Base de prueba.", '
          '"secciones": {"Leningrado y Pskov": {"texto": "Base de prueba: 12.4 ha nuevas; 77 ha más al sur.", '
          '"puntos": "Primero.\\nSegundo.\\n**Ojo**: ver https://ejemplo.org/informe"}}, "confianza": "Alta", '
          '"alternativas": ["Obras civiles.", "obras civiles."], "limitaciones": "Nubes en el periodo.",}\n```';
      final t = ImintReports.validate(raw, facts: facts, cap: ImintReports.cap(facts), sites: [site])!;
      expect(t.bluf, 'En las últimas 48 h sube la señal en 12,4 ha de Base de prueba.');
      final s = t.sections.single;
      expect(s.title, 'Leningrado y Pskov');
      expect(s.text, 'Base de prueba: 12.4 ha nuevas;');
      expect(s.bullets, ['Primero.', 'Segundo.', 'Ojo: ver']);
      expect(s.siteIds, [site.id], reason: 'sin lista de sitios: los que nombra');
      expect(t.confidence, ImintConfidence.medium);
      expect(t.alternatives, ['Obras civiles.']);
      expect(t.limitations, ['Nubes en el periodo.']);
      expect(t.problems, contains('Cifra que no está en los hechos: 77.'));
      expect(t.problems, contains('Confianza rebajada de alta a media: los hechos no dan para más.'));
    });

    test('quita cifras fuera de los hechos, recuentos sin revisar e intenciones', () {
      final t = ImintReports.validate(
        jsonEncode({
          'bluf':
              'Hay 40 vehículos en Base de prueba. Rusia prepara una ofensiva. No se puede saber si preparan un ataque. '
              'No se puede descartar un ataque.',
          'secciones': [
            {
              'titulo': 'Leningrado y Pskov',
              'texto': 'Unas 12,4 ha más brillantes desde el 18/12/2026. El 63 % del recuadro cambió.',
              'puntos': ['Se ven dos cazas.', 'Sin novedades en las 48 h.'],
            },
            {'titulo': 'Vacía', 'texto': 'Se ven 12 tanques.'},
          ],
          'confianza': 'media',
          'alternativas': ['Preparan un ataque inminente.', 'Una corta forestal.'],
        }),
        facts: facts,
        cap: ImintConfidence.high,
        sites: [site],
      )!;
      expect(t.bluf, 'No se puede saber si preparan un ataque.');
      final s = t.sections.single;
      expect(s.text, 'Unas 12,4 ha más brillantes desde el 18/12/2026.');
      expect(s.bullets, ['Sin novedades en las 48 h.']);
      expect(t.confidence, ImintConfidence.medium);
      expect(t.alternatives, ['Una corta forestal.']);
      expect(t.problems, contains('Recuento que no sale de una imagen revisada por el analista: «40 vehículos».'));
      expect(t.problems, contains('Recuento que no sale de una imagen revisada por el analista: «dos cazas».'));
      expect(t.problems, contains('Cifra que no está en los hechos: 63.'));
      expect(t.problems, contains('Sección «Vacía» vacía tras la validación: se quita.'));
      expect(t.problems.where((p) => p.startsWith('Afirmación de intención')), hasLength(3));
    });

    test('sin el JSON pedido no hay texto', () {
      expect(ImintReports.validate('Lo siento, no puedo.', facts: facts, cap: ImintConfidence.high), isNull);
      expect(ImintReports.validate('{"hola": 1}', facts: facts, cap: ImintConfidence.high), isNull);
      expect(ImintReports.validate('{"bluf": "Sin novedades."', facts: facts, cap: ImintConfidence.high), isNull);
    });

    test('la confianza que permiten los hechos', () {
      expect(ImintReports.cap(const {}), ImintConfidence.low);
      expect(ImintReports.cap(const {'sitios.vigilados': 10, 'sitios.sin_datos': 6}), ImintConfidence.low);
      expect(ImintReports.cap(const {'sitios.vigilados': 10}), ImintConfidence.medium);
      expect(
        ImintReports.cap(const {'sitios.vigilados': 10, 'cambios.vigentes': 1, 'cambios.confianza_max': 90}),
        ImintConfidence.high,
      );
      expect(
        ImintReports.cap(const {
          'sitios.vigilados': 10,
          'sitios.sin_datos': 3,
          'cambios.vigentes': 1,
          'cambios.confianza_max': 90,
        }),
        ImintConfidence.medium,
      );
      expect(
        ImintReports.cap(const {'sitios.vigilados': 10, 'cambios.vigentes': 1, 'cambios.confianza_max': 40}),
        ImintConfidence.low,
      );
      expect(
        ImintReports.cap(const {
          'sitios.vigilados': 10,
          'cambios.vigentes': 1,
          'cambios.confianza_max': 40,
          'alta.revisadas': 1,
        }),
        ImintConfidence.medium,
      );
    });

    test('claves de sitio, clase, tipo y zona', () {
      expect(ImintReports.siteKey('ru-kamenka'), 'kamenka');
      expect(ImintReports.siteKey('ru-kamenka', full: true), 'ru_kamenka');
      expect(ImintReports.siteKey('base-prueba'), 'base_prueba');
      expect(ImintReports.siteKey('user-Granja Ñu'), 'user_granja_nu');
      expect(ImintReports.classKey(VhrClass.largeAircraft), 'aviones_grandes');
      expect(ImintReports.kindKey(ChangeKind.vehiclesUp), 'material_sube');
      expect(ImintReports.zoneKey(ImintZone.ukraineBorder), 'ukraine_border');
    });
  });
}
