import 'dart:convert';

import 'package:centinela/core/imint.dart';
import 'package:centinela/core/vhr.dart';
import 'package:centinela/modules/watch/imint/imint_part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'part_test.dart' show Harness, filling, newPart, now, site;

const nato = ImintSite(
  id: 'fi-prueba',
  name: 'Base finlandesa de prueba',
  zone: ImintZone.natoNorth,
  side: ImintSide.nato,
  kind: SiteKind.base,
  lat: 61,
  lon: 28,
  priority: 1,
);

/// Del lado bielorruso y de prioridad 2: va al final de los lotes.
const minsk = ImintSite(
  id: 'by-prueba',
  name: 'Base bielorrusa de prueba',
  zone: ImintZone.belarus,
  side: ImintSide.belarus,
  kind: SiteKind.base,
  lat: 53,
  lon: 27,
);

/// Un sitio propio (la pantalla pone la zona y el lado).
ImintSite mine(String id, {ImintSide side = ImintSide.russia, double lat = 58, String name = ''}) => ImintSite(
  id: id,
  name: name.isEmpty ? 'Mi sitio $id' : name,
  zone: ImintZone.leningrad,
  side: side,
  kind: SiteKind.base,
  lat: lat,
  lon: 30,
  why: 'Lo pongo yo.',
  priority: 1,
);

WatchStore copy(WatchStore s) => WatchStore.fromJson(jsonDecode(jsonEncode(s.toJson())));

ImintActivate pin(String id, {bool active = true, String reason = '', DateTime? at}) =>
    ImintActivate(source: 'pantalla', at: at ?? now, siteId: id, active: active, reason: reason);

void main() {
  group('zonas activas', () {
    test('fijar y quitar: va primero en los lotes, pide alta resolución y se guarda', () async {
      final many = [
        site,
        nato,
        minsk,
        for (var i = 0; i < 8; i++)
          ImintSite(
            id: 'ru-s$i',
            name: 'Sitio $i',
            zone: ImintZone.kola,
            side: ImintSide.russia,
            kind: SiteKind.base,
            lat: 68 + i * 0.1,
            lon: 33,
            priority: 1,
          ),
      ];
      final h = Harness(newPart(sites: many));
      await h.analyze();
      expect(h.last<ImintBoard>().active, isEmpty);
      expect(h.part.collectors, hasLength(2));
      expect(h.part.collectors.first.sources.single.name, isNot(contains(minsk.name)), reason: 'prioridad 2: al final');

      await h.publish(pin(minsk.id, reason: 'La sigo yo.'));
      final z = h.last<ImintBoard>().active.single;
      expect(z.siteId, minsk.id);
      expect(z.auto, isFalse);
      expect(z.until, isNull);
      expect(z.since, now);
      expect(z.reason, 'La sigo yo.');
      expect(h.part.isActive(minsk.id, now), isTrue);
      expect(h.part.collectors.first.sources.single.name, contains('lote 1 (${minsk.name}'), reason: 'primero en los lotes');
      final cue = h.all<VhrCue>().single;
      expect(cue.site.id, minsk.id);
      expect(cue.reason, 'Zona activa (fijada). La sigo yo.');

      // Un sitio que no existe no se activa.
      await h.publish(pin('no-existe'));
      expect(h.last<ImintBoard>().active, hasLength(1));

      // Se guarda: tras leer, sigue activa y no vuelve a pedir antes de 12 h.
      final again = Harness(newPart(sites: many), store: copy(h.store));
      again.clock = now.add(const Duration(hours: 1));
      await again.analyze();
      expect(again.last<ImintBoard>().active.single.reason, 'La sigo yo.');
      expect(again.part.collectors.first.sources.single.name, contains(minsk.name));
      expect(again.all<VhrCue>(), isEmpty);

      // Quitar.
      await h.publish(pin(minsk.id, active: false));
      expect(h.last<ImintBoard>().active, isEmpty);
      expect(h.part.isActive(minsk.id, now), isFalse);
      expect(h.part.collectors.first.sources.single.name, isNot(contains(minsk.name)));
    });

    test('se activa sola 14 días tras un cambio importante nuevo y caduca', () async {
      final h = Harness(newPart());
      await h.part.load(h.store);
      h.part.putMeasures(h.store, site, filling(site.id, now.subtract(const Duration(days: 1))));
      await h.analyze();
      final change = h.last<ImintBoard>().changes.single;
      expect(change.level, ChangeLevel.warning);
      final z = h.last<ImintBoard>().active.single;
      expect(z.siteId, site.id);
      expect(z.auto, isTrue);
      expect(z.since, now);
      expect(z.until, now.add(ImintPart.activeFor));
      expect(z.reason, startsWith('Cambio importante: más vehículos o material desde el '));

      // Pide alta resolución al momento, con el cambio.
      final cue = h.all<VhrCue>().single;
      expect(cue.changeId, change.id);
      expect(cue.site.id, site.id);
      expect(cue.reason, contains('Cambio importante en Base de prueba'));

      // El mismo cambio no la alarga ni vuelve a pedir antes de 12 h.
      h.clock = now.add(const Duration(hours: 6));
      await h.analyze();
      expect(h.last<ImintBoard>().active.single.until, now.add(ImintPart.activeFor));
      expect(h.all<VhrCue>(), hasLength(1));
      h.clock = now.add(ImintPart.cueEvery);
      await h.analyze();
      expect(h.all<VhrCue>(), hasLength(2));
      expect(h.last<VhrCue>().reason, startsWith('Zona activa (automática). Cambio importante'));
      expect(h.last<VhrCue>().changeId, change.id);

      // Caduca a los 14 días.
      h.clock = now.add(ImintPart.activeFor - const Duration(minutes: 1));
      await h.analyze();
      expect(h.last<ImintBoard>().active, hasLength(1));
      h.clock = now.add(ImintPart.activeFor);
      await h.analyze();
      expect(h.last<ImintBoard>().active, isEmpty);
      expect(h.part.isActive(site.id, h.clock), isFalse);
      final cues = h.all<VhrCue>().length;
      h.clock = h.clock.add(ImintPart.cueEvery);
      await h.analyze();
      expect(h.all<VhrCue>(), hasLength(cues), reason: 'caducada, ya no pide');
    });

    test('una zona fijada no se vuelve automática; un cambio importante nuevo pide al momento', () async {
      final h = Harness(newPart());
      await h.part.load(h.store);
      await h.publish(pin(site.id));
      expect(h.all<VhrCue>(), hasLength(1));
      h.clock = now.add(const Duration(hours: 1));
      h.part.putMeasures(h.store, site, filling(site.id, now.subtract(const Duration(days: 1))));
      await h.analyze();
      final z = h.last<ImintBoard>().active.single;
      expect(z.auto, isFalse);
      expect(z.until, isNull);
      expect(z.reason, 'Fijada por el usuario');
      expect(h.all<VhrCue>(), hasLength(2), reason: 'el cambio importante nuevo no espera a las 12 h');
      expect(h.last<VhrCue>().changeId, h.last<ImintBoard>().changes.single.id);
    });

    test('VhrCue solo del lado ruso o bielorruso, como mucho cada 12 h', () async {
      final user = mine('user-casa');
      expect(ImintPart.vhrEligible(site), isTrue);
      expect(ImintPart.vhrEligible(minsk), isTrue);
      expect(ImintPart.vhrEligible(nato), isFalse);
      expect(ImintPart.vhrEligible(user), isFalse, reason: 'los propios, solo a 10 m');

      final h = Harness(newPart(sites: [site, nato, minsk]));
      await h.part.load(h.store);
      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: user));
      for (final id in [site.id, nato.id, minsk.id, user.id]) {
        await h.publish(pin(id));
      }
      expect(h.last<ImintBoard>().active.map((z) => z.siteId).toSet(), {site.id, nato.id, minsk.id, user.id});
      expect(h.all<VhrCue>().map((c) => c.site.id), unorderedEquals([site.id, minsk.id]));

      // Volver a fijarla no pide otra vez.
      await h.publish(pin(site.id, reason: 'Otra vez'));
      expect(h.all<VhrCue>(), hasLength(2));

      h.clock = now.add(const Duration(hours: 6));
      await h.analyze();
      expect(h.all<VhrCue>(), hasLength(2));
      h.clock = now.add(ImintPart.cueEvery - const Duration(minutes: 1));
      await h.analyze();
      expect(h.all<VhrCue>(), hasLength(2));
      h.clock = now.add(ImintPart.cueEvery);
      await h.analyze();
      expect(h.all<VhrCue>().skip(2).map((c) => c.site.id), unorderedEquals([site.id, minsk.id]));
      expect(h.all<VhrCue>().every((c) => ImintPart.vhrEligible(c.site)), isTrue);
    });

    test('mira el catálogo en cada vuelta sea cual sea su prioridad', () async {
      const slow = ImintSite(
        id: 'base-lenta',
        name: 'Base lenta',
        zone: ImintZone.leningrad,
        side: ImintSide.russia,
        kind: SiteKind.base,
        lat: 58,
        lon: 30,
        signals: {ImintSignal.vehicles},
      );
      final h = Harness(newPart(sites: [slow]));
      await h.collect();
      final searches = h.pc.count('/stac/');
      h.clock = now.add(const Duration(hours: 6));
      await h.collect();
      expect(h.pc.count('/stac/'), searches, reason: 'prioridad 2: una vuelta de cada dos');
      await h.publish(pin(slow.id, at: h.clock));
      await h.collect();
      expect(h.pc.count('/stac/'), greaterThan(searches), reason: 'zona activa: en cada vuelta');
    });
  });

  group('sitios propios', () {
    test('prioridad 2, solo a 10 m, se guardan y se quitan con su serie', () async {
      final h = Harness(newPart());
      await h.part.load(h.store);
      final user = mine('user-granja', name: 'Granja vigilada');
      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: user));
      var b = h.last<ImintBoard>();
      final got = b.sites.singleWhere((s) => s.id == user.id);
      expect(got.priority, 2, reason: 'entran con prioridad 2');
      expect(got.name, 'Granja vigilada');
      expect(got.zone, ImintZone.leningrad);
      expect(got.side, ImintSide.russia);
      expect(b.status.containsKey(user.id), isTrue);
      expect(h.part.collectors.single.sources.single.name, contains('Granja vigilada'), reason: 'entra en los lotes');

      // Sin «user-» no es un sitio propio.
      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: mine('mio')));
      expect(h.last<ImintBoard>().sites.map((s) => s.id), isNot(contains('mio')));

      // Se mide como los demás; un cambio importante lo activa, pero nunca pide alta resolución.
      h.part.putMeasures(h.store, got, filling(user.id, now.subtract(const Duration(days: 1))));
      await h.analyze();
      b = h.last<ImintBoard>();
      final change = b.changes.singleWhere((c) => c.siteId == user.id);
      expect(change.level, ChangeLevel.warning);
      expect(b.active.single.siteId, user.id);
      expect(h.alerts.single.key, ImintPart.alertKey(change.id));
      h.clock = now.add(ImintPart.cueEvery);
      await h.analyze();
      expect(h.all<VhrCue>(), isEmpty);

      // Se guarda.
      final stored = copy(h.store);
      final again = Harness(newPart(), store: stored);
      again.clock = h.clock;
      await again.analyze();
      final ab = again.last<ImintBoard>();
      expect(ab.sites.singleWhere((s) => s.id == user.id).priority, 2);
      expect(ab.changes.single.siteId, user.id);
      expect(ab.active.single.siteId, user.id);
      expect(again.part.series(stored, user.id), isNotEmpty);
      expect(again.alerts, isEmpty, reason: 'ya se avisó');

      // Se quita con su serie.
      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: user, remove: true));
      b = h.last<ImintBoard>();
      expect(b.sites.map((s) => s.id), [site.id]);
      expect(b.status.containsKey(user.id), isFalse);
      expect(b.changes, isEmpty);
      expect(b.active, isEmpty);
      expect(h.part.series(h.store, user.id), isEmpty);
      expect(h.store.part(ImintPart.seriesPart(user.id)), isNull);
    });

    test('tope de 30, sitios no válidos y recuadro movido', () async {
      final h = Harness(newPart());
      await h.part.load(h.store);
      for (var i = 0; i < ImintPart.maxUserSites; i++) {
        h.bus.publish(ImintUserSite(source: 'pantalla', at: now, site: mine('user-$i', lat: 55 + i * 0.1)));
      }
      await h.settle();
      int users() => h.last<ImintBoard>().sites.where((s) => ImintPart.isUserSite(s.id)).length;
      expect(users(), ImintPart.maxUserSites);
      expect(h.part.collectors, hasLength(4), reason: '31 sitios en lotes de 8');

      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: mine('user-sobra')));
      expect(users(), ImintPart.maxUserSites);
      expect(h.last<ImintBoard>().sites.map((s) => s.id), isNot(contains('user-sobra')));
      expect(h.last<ImintBoard>().note, contains('Tope de 30 sitios propios'));

      // Cambiar uno que ya está sí se puede; si se mueve, su serie se borra.
      final moved = mine('user-0', lat: 54, name: 'Movido');
      h.part.putMeasures(h.store, h.part.sites.singleWhere((s) => s.id == 'user-0'), filling('user-0', now));
      expect(h.part.series(h.store, 'user-0'), isNotEmpty);
      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: moved));
      expect(h.last<ImintBoard>().sites.singleWhere((s) => s.id == 'user-0').name, 'Movido');
      expect(h.part.series(h.store, 'user-0'), isEmpty);
      expect(h.last<ImintBoard>().note, isNot(contains('Tope')));

      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: moved, remove: true));
      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: mine('user-sobra')));
      expect(users(), ImintPart.maxUserSites);
      expect(h.last<ImintBoard>().sites.map((s) => s.id), contains('user-sobra'));

      await h.publish(ImintUserSite(source: 'pantalla', at: now, site: mine('user-malo', lat: 200)));
      expect(h.last<ImintBoard>().sites.map((s) => s.id), isNot(contains('user-malo')));
      expect(h.last<ImintBoard>().note, contains('no válido'));
    });
  });
}
